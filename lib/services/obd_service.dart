import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' as fbp;
import 'package:flutter_bluetooth_classic_serial/flutter_bluetooth_classic.dart'
    as fbc;

import '../models/diagnostic_models.dart';
import '../models/telemetry_data.dart';
import 'obd_command_guard.dart';
import 'obd_demo_simulator.dart';
import 'obd_parser.dart';

enum ObdConnectionMode { disconnected, connecting, classicSpp, ble, demo }

/// Manual / automatic CAN protocol preference tuned for 2009/2010 Civic R16A (`var.2`).
enum ObdProtocolPreference {
  auto,
  can11BitAtsp6,
  can29BitAtsp7,
}

extension ObdProtocolPreferenceX on ObdProtocolPreference {
  String get shortLabel {
    switch (this) {
      case ObdProtocolPreference.auto:
        return 'Auto';
      case ObdProtocolPreference.can11BitAtsp6:
        return 'CAN 11-bit ATSP6';
      case ObdProtocolPreference.can29BitAtsp7:
        return 'CAN 29-bit ATSP7';
    }
  }

  String get displayLabel {
    switch (this) {
      case ObdProtocolPreference.auto:
        return 'Auto (ATSP6 → ATSP7 → ATSP0)';
      case ObdProtocolPreference.can11BitAtsp6:
        return 'CAN 11-bit 500k (ATSP6)';
      case ObdProtocolPreference.can29BitAtsp7:
        return 'CAN 29-bit 500k (ATSP7)';
    }
  }

  List<String> get candidates {
    switch (this) {
      case ObdProtocolPreference.auto:
        return const ['ATSP6', 'ATSP7', 'ATSP0'];
      case ObdProtocolPreference.can11BitAtsp6:
        return const ['ATSP6'];
      case ObdProtocolPreference.can29BitAtsp7:
        return const ['ATSP7'];
    }
  }
}

class ObdConnectionStateInfo {
  final ObdConnectionMode mode;
  final String deviceName;
  final String deviceAddress;
  final String statusMessage;
  final String protocol;

  const ObdConnectionStateInfo({
    required this.mode,
    this.deviceName = '',
    this.deviceAddress = '',
    this.statusMessage = 'Disconnected',
    this.protocol = '',
  });

  bool get isConnected =>
      mode == ObdConnectionMode.classicSpp ||
      mode == ObdConnectionMode.ble ||
      mode == ObdConnectionMode.demo;

  bool get isRealHardware =>
      mode == ObdConnectionMode.classicSpp || mode == ObdConnectionMode.ble;
}

class ObdDeviceDescriptor {
  final String name;
  final String address;
  final bool isBle;
  final fbp.BluetoothDevice? bleDevice;

  const ObdDeviceDescriptor({
    required this.name,
    required this.address,
    required this.isBle,
    this.bleDevice,
  });
}

/// Optional transport seam used in unit tests to verify prompt queuing,
/// Civic `var.2` CAN init fallback, resilient polling, and backoff timing.
@visibleForTesting
abstract class ObdTestTransport {
  Stream<String> get onData;
  Stream<void> get onDisconnected;
  Future<void> write(String payload);
  Future<void> close();
}

/// Dual-mode strictly READ-ONLY OBD2 manager.
///
/// Supports BOTH Bluetooth Classic (SPP) and Bluetooth Low Energy (BLE)
/// strictly over data profiles (never touches A2DP / HFP audio focus).
/// All outgoing commands pass through [ObdCommandGuard.assertReadOnly].
class ObdService {
  static const int maxChartPoints = 50;
  static const int _maxReconnectAttempts = 5;

  /// Reconnect backoff schedule (seconds) for genuine SPP/BLE socket drops.
  static const List<int> reconnectBackoffSeconds = [3, 5, 10];

  /// Inter-command pacing during ELM327 / Vgate iCar2 BT3.0 initialization.
  static const Duration _initInterCommandDelay = Duration(milliseconds: 125);
  static const Duration _pollInterCommandDelay = Duration(milliseconds: 25);
  static const Duration _atzTimeout = Duration(milliseconds: 5000);
  static const Duration _initCmdTimeout = Duration(milliseconds: 2500);
  static const Duration _protocolCheckTimeout = Duration(milliseconds: 3500);
  static const Duration _defaultCmdTimeout = Duration(milliseconds: 3000);
  static const Duration _pollCmdTimeout = Duration(milliseconds: 2500);
  static const Duration _sppHandshakeTimeout = Duration(seconds: 12);
  static const Duration _sppStreamReadyDelay = Duration(milliseconds: 300);

  static const List<String> civicVar2InitSequence = [
    'ATZ',
    'ATE0',
    'ATL0',
    'ATS0',
    'ATH0',
    'ATAT1',
    'ATST96',
  ];

  final fbc.FlutterBluetoothClassic? _classicOverride;
  fbc.FlutterBluetoothClassic? _classicLazy;
  fbc.FlutterBluetoothClassic get _classic =>
      _classicOverride ?? (_classicLazy ??= fbc.FlutterBluetoothClassic());

  final ObdDemoSimulator _simulator = ObdDemoSimulator();
  final ObdTestTransport? _testTransport;
  final Duration _initDelay;
  final Duration _atzSettleDelay;
  final Duration _pollDelay;

  final ValueNotifier<TelemetrySnapshot> telemetryNotifier =
      ValueNotifier<TelemetrySnapshot>(TelemetrySnapshot.empty());
  final ValueNotifier<ObdConnectionStateInfo> connectionNotifier =
      ValueNotifier<ObdConnectionStateInfo>(
    const ObdConnectionStateInfo(mode: ObdConnectionMode.disconnected),
  );
  final ValueNotifier<Set<int>> supportedPidsNotifier =
      ValueNotifier<Set<int>>(_defaultAllCivicPids);
  final ValueNotifier<ObdProtocolPreference> protocolPreferenceNotifier =
      ValueNotifier<ObdProtocolPreference>(ObdProtocolPreference.auto);

  final StreamController<TelemetrySnapshot> _telemetryController =
      StreamController<TelemetrySnapshot>.broadcast();
  Stream<TelemetrySnapshot> get telemetryStream => _telemetryController.stream;

  final Map<String, SensorStat> sessionStats = {};
  final List<TelemetrySnapshot> chartHistory = [];

  double? minCrankingVoltage;
  double _runningVoltSum = 0;
  int _runningVoltCount = 0;
  int activeDtcCount = 0;

  // Classic SPP state
  StreamSubscription<fbc.BluetoothData>? _classicDataSub;
  StreamSubscription<fbc.BluetoothConnectionState>? _classicConnSub;

  // BLE state
  fbp.BluetoothDevice? _bleDevice;
  fbp.BluetoothCharacteristic? _bleWriteChar;
  fbp.BluetoothCharacteristic? _bleNotifyChar;
  StreamSubscription<List<int>>? _bleNotifySub;
  StreamSubscription<fbp.BluetoothConnectionState>? _bleConnSub;

  // Test transport state
  StreamSubscription<String>? _testDataSub;
  StreamSubscription<void>? _testDisconnectSub;

  // Response accumulation & strict prompt-based command serialization
  final StringBuffer _rxBuffer = StringBuffer();
  Completer<String>? _pendingCompleter;
  Future<void> _commandChain = Future.value();

  // Polling, init guard, epoch tracking & reconnect
  Timer? _demoTimer;
  Timer? _pollTimer;
  Timer? _reconnectTimer;
  bool _isPolling = false;
  bool _isInitializing = false;
  int _pollCycle = 0;
  int _reconnectAttempts = 0;
  int _connectionEpoch = 0;
  bool _userDisconnected = true;
  ObdDeviceDescriptor? _lastDevice;
  bool _disposed = false;

  static const Set<int> _defaultAllCivicPids = {
    0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E,
    0x0F, 0x10, 0x11, 0x14, 0x15, 0x1F, 0x21, 0x31,
  };

  ObdService({
    fbc.FlutterBluetoothClassic? classic,
    @visibleForTesting this._testTransport,
    @visibleForTesting Duration? initInterCommandDelay,
    @visibleForTesting Duration? atzSettleDelay,
    @visibleForTesting Duration? pollInterCommandDelay,
  })  : _classicOverride = classic,
        _initDelay = initInterCommandDelay ?? _initInterCommandDelay,
        _atzSettleDelay = atzSettleDelay ?? const Duration(milliseconds: 400),
        _pollDelay = pollInterCommandDelay ?? _pollInterCommandDelay;

  /// Computes the reconnect backoff delay for zero-based [attemptIndex] (`3s`, `5s`, `10s`).
  static Duration backoffForAttempt(int attemptIndex) {
    final idx = math.min(
      math.max(0, attemptIndex),
      reconnectBackoffSeconds.length - 1,
    );
    return Duration(seconds: reconnectBackoffSeconds[idx]);
  }

  /// Updates the preferred CAN protocol (`Auto`, `ATSP6`, or `ATSP7`).
  void setProtocolPreference(ObdProtocolPreference preference) {
    protocolPreferenceNotifier.value = preference;
  }

  /// Returns `true` if a PID should be shown in UI (auto-hides unsupported PIDs).
  bool isPidSupported(int? pid) {
    if (pid == null) return true;
    final set = supportedPidsNotifier.value;
    if (set.isEmpty) return true;
    return set.contains(pid);
  }

  double? get avgRunningVoltage =>
      _runningVoltCount == 0 ? null : _runningVoltSum / _runningVoltCount;

  /// Triggers the simulated 0–100 km/h sprint when running in Demo Mode.
  void triggerDemoSprint() {
    if (connectionNotifier.value.mode == ObdConnectionMode.demo) {
      _simulator.triggerZeroToHundredSprint();
    }
  }

  /// Starts realistic offline Demo Mode.
  void startDemoMode() {
    _stopAllTransports(markUserDisconnected: true);
    resetSessionStats();
    supportedPidsNotifier.value = _defaultAllCivicPids;
    connectionNotifier.value = const ObdConnectionStateInfo(
      mode: ObdConnectionMode.demo,
      deviceName: 'Civic R16A Simulator',
      statusMessage: 'DEMO MODE ACTIVE',
      protocol: 'Simulated CAN 11/500',
    );
    minCrankingVoltage = 10.9;
    _pushSnapshot(_simulator.nextSnapshot(const Duration(milliseconds: 250)));

    _demoTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_disposed) return;
      _pushSnapshot(_simulator.nextSnapshot(const Duration(milliseconds: 250)));
    });
  }

  /// Stops Demo Mode or disconnects any active Bluetooth adapter.
  Future<void> disconnect() async {
    await _stopAllTransports(markUserDisconnected: true);
    if (!_disposed) {
      connectionNotifier.value = const ObdConnectionStateInfo(
        mode: ObdConnectionMode.disconnected,
        statusMessage: 'Disconnected',
      );
    }
  }

  /// Lists paired Bluetooth Classic (SPP) devices.
  Future<List<ObdDeviceDescriptor>> getPairedClassicDevices() async {
    try {
      final devices = await _classic.getPairedDevices();
      return devices
          .map((d) => ObdDeviceDescriptor(
                name: d.name.isEmpty ? 'OBD2 Device' : d.name,
                address: d.address,
                isBle: false,
              ))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Scans nearby BLE devices (e.g., Vgate iCar2 BLE).
  Stream<List<ObdDeviceDescriptor>> scanBleDevices({
    Duration timeout = const Duration(seconds: 6),
  }) {
    final controller = StreamController<List<ObdDeviceDescriptor>>();
    final found = <String, ObdDeviceDescriptor>{};

    final sub = fbp.FlutterBluePlus.onScanResults.listen((results) {
      for (final r in results) {
        final name = r.device.platformName.isNotEmpty
            ? r.device.platformName
            : r.advertisementData.advName;
        final id = r.device.remoteId.str;
        found[id] = ObdDeviceDescriptor(
          name: name.isEmpty ? 'BLE Device ($id)' : name,
          address: id,
          isBle: true,
          bleDevice: r.device,
        );
      }
      if (!controller.isClosed) {
        controller.add(found.values.toList());
      }
    });

    () async {
      try {
        await fbp.FlutterBluePlus.startScan(timeout: timeout);
      } catch (e) {
        if (!controller.isClosed) controller.addError(e);
      } finally {
        await sub.cancel();
        if (!controller.isClosed) await controller.close();
      }
    }();

    return controller.stream;
  }

  Future<void> stopBleScan() async {
    try {
      await fbp.FlutterBluePlus.stopScan();
    } catch (_) {}
  }

  /// Attaches an injected [ObdTestTransport] and runs Civic `var.2` initialization.
  @visibleForTesting
  Future<bool> connectTestTransport({
    String deviceName = 'V-LINK (Test)',
    String deviceAddress = '00:11:22:33:44:55',
    bool startPolling = true,
  }) async {
    final transport = _testTransport;
    if (transport == null) return false;

    await _stopAllTransports(markUserDisconnected: false);
    final epoch = _connectionEpoch;
    _lastDevice = ObdDeviceDescriptor(
      name: deviceName,
      address: deviceAddress,
      isBle: false,
    );
    _userDisconnected = false;

    _testDataSub = transport.onData.listen((chunk) {
      if (epoch == _connectionEpoch) {
        _onRawChunk(chunk);
      }
    });
    _testDisconnectSub = transport.onDisconnected.listen((_) {
      if (epoch == _connectionEpoch) {
        _handleUnexpectedDisconnect(epoch);
      }
    });

    connectionNotifier.value = ObdConnectionStateInfo(
      mode: ObdConnectionMode.classicSpp,
      deviceName: deviceName,
      deviceAddress: deviceAddress,
      statusMessage: 'Initializing Civic CAN...',
    );

    await _initializeElm327(epoch);
    if (epoch != _connectionEpoch || _disposed) return false;
    _reconnectAttempts = 0;
    if (startPolling) {
      _startPollingLoop(epoch);
    }
    return true;
  }

  /// Connects to a paired Classic SPP ELM327 / Vgate iCar2 (`V-LINK`) adapter.
  ///
  /// Waits for the native RFCOMM `onConnectionChanged(isConnected: true)` event
  /// PLUS a short stream-ready settle delay before transmitting `ATZ`, eliminating
  /// the `Connected / Disconnected` race in `flutter_bluetooth_classic_serial`.
  Future<bool> connectClassic(ObdDeviceDescriptor device) async {
    await _stopAllTransports(markUserDisconnected: false);
    final epoch = _connectionEpoch;
    _lastDevice = device;
    _userDisconnected = false;

    connectionNotifier.value = ObdConnectionStateInfo(
      mode: ObdConnectionMode.connecting,
      deviceName: device.name,
      deviceAddress: device.address,
      statusMessage: 'Connecting SPP...',
    );

    final handshakeCompleter = Completer<bool>();
    final targetAddr = device.address.toUpperCase();
    bool handshakeDone = false;

    try {
      // Subscribe BEFORE invoking connect() so we never miss the native event.
      _classicDataSub = _classic.onDataReceived.listen((event) {
        if (epoch != _connectionEpoch) return;
        final evAddr = event.deviceAddress.toUpperCase();
        if (evAddr.isNotEmpty && evAddr != targetAddr) return;
        _onRawChunk(utf8.decode(event.data, allowMalformed: true));
      });

      _classicConnSub = _classic.onConnectionChanged.listen((state) {
        if (epoch != _connectionEpoch) return;
        final evAddr = state.deviceAddress.toUpperCase();
        if (evAddr.isNotEmpty && evAddr != targetAddr) return;

        if (!handshakeDone) {
          if (state.isConnected) {
            handshakeDone = true;
            if (!handshakeCompleter.isCompleted) {
              handshakeCompleter.complete(true);
            }
          } else {
            handshakeDone = true;
            if (!handshakeCompleter.isCompleted) {
              handshakeCompleter.complete(false);
            }
          }
          return;
        }

        if (!state.isConnected &&
            connectionNotifier.value.mode == ObdConnectionMode.classicSpp) {
          _handleUnexpectedDisconnect(epoch);
        }
      });

      final initiated = await _classic.connect(device.address);
      if (!initiated) {
        if (epoch == _connectionEpoch) {
          connectionNotifier.value = const ObdConnectionStateInfo(
            mode: ObdConnectionMode.disconnected,
            statusMessage: 'SPP connect rejected',
          );
        }
        return false;
      }

      // Wait for real RFCOMM socket establishment.
      final socketReady = await handshakeCompleter.future.timeout(
        _sppHandshakeTimeout,
        onTimeout: () => false,
      );

      if (epoch != _connectionEpoch || _disposed) return false;
      if (!socketReady) {
        _handleUnexpectedDisconnect(epoch);
        return false;
      }

      // Give native ConnectTask time to assign inputStream/outputStream & enter readData().
      await Future<void>.delayed(_sppStreamReadyDelay);
      if (epoch != _connectionEpoch || _disposed) return false;

      connectionNotifier.value = ObdConnectionStateInfo(
        mode: ObdConnectionMode.classicSpp,
        deviceName: device.name,
        deviceAddress: device.address,
        statusMessage: 'Initializing Civic CAN...',
      );

      await _initializeElm327(epoch);
      if (epoch != _connectionEpoch || _disposed) return false;

      _reconnectAttempts = 0;
      _startPollingLoop(epoch);
      return true;
    } catch (e) {
      if (epoch == _connectionEpoch && !_disposed) {
        connectionNotifier.value = ObdConnectionStateInfo(
          mode: ObdConnectionMode.disconnected,
          deviceName: device.name,
          deviceAddress: device.address,
          statusMessage: 'SPP failed: $e',
        );
        _handleUnexpectedDisconnect(epoch);
      }
      return false;
    }
  }

  /// Connects to a BLE ELM327 / Vgate iCar2 adapter (strictly data GATT only).
  Future<bool> connectBle(ObdDeviceDescriptor device) async {
    await _stopAllTransports(markUserDisconnected: false);
    final epoch = _connectionEpoch;
    _lastDevice = device;
    _userDisconnected = false;

    final bleDev = device.bleDevice;
    if (bleDev == null) return false;

    connectionNotifier.value = ObdConnectionStateInfo(
      mode: ObdConnectionMode.connecting,
      deviceName: device.name,
      deviceAddress: device.address,
      statusMessage: 'Connecting BLE...',
    );

    try {
      await stopBleScan();
      await bleDev.connect(
        license: fbp.License.nonprofit,
        timeout: const Duration(seconds: 15),
      );
      if (epoch != _connectionEpoch || _disposed) return false;
      _bleDevice = bleDev;

      _bleConnSub = bleDev.connectionState.listen((state) {
        if (epoch != _connectionEpoch) return;
        if (state == fbp.BluetoothConnectionState.disconnected &&
            connectionNotifier.value.mode == ObdConnectionMode.ble) {
          _handleUnexpectedDisconnect(epoch);
        }
      });

      final services = await bleDev.discoverServices();
      final matched = _findElmBleCharacteristics(services);
      if (matched == null) {
        await bleDev.disconnect();
        if (epoch == _connectionEpoch) {
          connectionNotifier.value = const ObdConnectionStateInfo(
            mode: ObdConnectionMode.disconnected,
            statusMessage: 'No compatible ELM327 GATT service found',
          );
        }
        return false;
      }

      _bleNotifyChar = matched.notify;
      _bleWriteChar = matched.write;

      await _bleNotifyChar!.setNotifyValue(true);
      _bleNotifySub = _bleNotifyChar!.onValueReceived.listen((bytes) {
        if (epoch != _connectionEpoch) return;
        _onRawChunk(utf8.decode(bytes, allowMalformed: true));
      });

      connectionNotifier.value = ObdConnectionStateInfo(
        mode: ObdConnectionMode.ble,
        deviceName: device.name,
        deviceAddress: device.address,
        statusMessage: 'Initializing Civic CAN...',
      );

      await _initializeElm327(epoch);
      if (epoch != _connectionEpoch || _disposed) return false;

      _reconnectAttempts = 0;
      _startPollingLoop(epoch);
      return true;
    } catch (e) {
      if (epoch == _connectionEpoch && !_disposed) {
        connectionNotifier.value = ObdConnectionStateInfo(
          mode: ObdConnectionMode.disconnected,
          deviceName: device.name,
          deviceAddress: device.address,
          statusMessage: 'BLE failed: $e',
        );
      }
      return false;
    }
  }

  /// Auto-matches common Vgate iCar2 / ELM327 BLE GATT UUIDs (`FFF0`, `FFE0`, `18F0`).
  ({fbp.BluetoothCharacteristic notify, fbp.BluetoothCharacteristic write})?
      _findElmBleCharacteristics(List<fbp.BluetoothService> services) {
    const preferredServices = ['fff0', 'ffe0', '18f0', 'e7810a71'];
    fbp.BluetoothCharacteristic? fallbackNotify;
    fbp.BluetoothCharacteristic? fallbackWrite;

    for (final s in services) {
      final uuid = s.uuid.str.toLowerCase();
      final isPreferred = preferredServices.any((p) => uuid.contains(p));
      fbp.BluetoothCharacteristic? notify;
      fbp.BluetoothCharacteristic? write;

      for (final c in s.characteristics) {
        if (c.properties.notify || c.properties.indicate) {
          notify ??= c;
          fallbackNotify ??= c;
        }
        if (c.properties.write || c.properties.writeWithoutResponse) {
          write ??= c;
          fallbackWrite ??= c;
        }
      }

      if (isPreferred && notify != null && write != null) {
        return (notify: notify, write: write);
      }
    }

    if (fallbackNotify != null && fallbackWrite != null) {
      return (notify: fallbackNotify, write: fallbackWrite);
    }
    return null;
  }

  /// Sends a strictly validated READ-ONLY command through the serialized `>` prompt queue.
  ///
  /// Never transmits a subsequent command until the previous response ends with `>`
  /// (or hits [timeout]), followed by [postDelay]. Timeouts and `NO DATA` / `?` / `STOPPED`
  /// responses never close the Bluetooth socket; only genuine I/O write errors do.
  Future<String> sendReadOnlyCommand(
    String rawCommand, {
    Duration? timeout,
    Duration postDelay = Duration.zero,
  }) {
    // Hard safety guard before queuing or transmitting anything!
    final safeCommand = ObdCommandGuard.assertReadOnly(rawCommand);
    final effectiveTimeout = timeout ??
        (safeCommand == 'ATZ' ? _atzTimeout : _defaultCmdTimeout);
    final queuedEpoch = _connectionEpoch;

    final completer = Completer<String>();
    _commandChain = _commandChain.then((_) async {
      if (_disposed || queuedEpoch != _connectionEpoch) {
        completer.complete('');
        return;
      }

      final mode = connectionNotifier.value.mode;
      if (mode != ObdConnectionMode.classicSpp &&
          mode != ObdConnectionMode.ble) {
        completer.complete('');
        return;
      }

      _rxBuffer.clear();
      final cmdCompleter = Completer<String>();
      _pendingCompleter = cmdCompleter;

      try {
        final payload = '$safeCommand\r';
        if (_testTransport != null) {
          await _testTransport.write(payload);
        } else if (mode == ObdConnectionMode.classicSpp) {
          await _classic.sendString(payload);
        } else if (mode == ObdConnectionMode.ble && _bleWriteChar != null) {
          final bytes = utf8.encode(payload);
          await _bleWriteChar!.write(
            bytes,
            withoutResponse: _bleWriteChar!.properties.writeWithoutResponse &&
                !_bleWriteChar!.properties.write,
          );
        } else {
          completer.complete('');
          return;
        }
      } catch (_) {
        // Genuine transport / socket write failure — trigger reconnect for this epoch.
        if (!cmdCompleter.isCompleted) cmdCompleter.complete('');
        _pendingCompleter = null;
        completer.complete('');
        if (queuedEpoch == _connectionEpoch) {
          _handleUnexpectedDisconnect(queuedEpoch);
        }
        return;
      }

      String response;
      try {
        response = await cmdCompleter.future.timeout(
          effectiveTimeout,
          onTimeout: () {
            final partial = _rxBuffer.toString();
            _rxBuffer.clear();
            return partial;
          },
        );
      } finally {
        if (identical(_pendingCompleter, cmdCompleter)) {
          _pendingCompleter = null;
        }
      }

      if (postDelay > Duration.zero &&
          !_disposed &&
          queuedEpoch == _connectionEpoch) {
        await Future<void>.delayed(postDelay);
      }

      completer.complete(response);
    });

    return completer.future;
  }

  void _onRawChunk(String chunk) {
    if (chunk.isEmpty) return;
    final sanitized = chunk.replaceAll('\x00', '');
    if (sanitized.isEmpty) return;

    _rxBuffer.write(sanitized);
    if (_rxBuffer.toString().contains('>')) {
      final full = _rxBuffer.toString();
      _rxBuffer.clear();
      final pending = _pendingCompleter;
      if (pending != null && !pending.isCompleted) {
        pending.complete(full);
      }
    }
  }

  /// Sends an init AT command with up to 2 attempts if empty/unprompted.
  Future<String> _sendInitCommandWithRetry(
    String cmd, {
    required Duration timeout,
    required int epoch,
  }) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      if (_disposed || epoch != _connectionEpoch) return '';
      final raw = await sendReadOnlyCommand(
        cmd,
        timeout: timeout,
        postDelay: _initDelay,
      );
      final upper = raw.toUpperCase();
      if (upper.contains('>') || upper.contains('OK') || upper.contains('ELM')) {
        return raw;
      }
      if (attempt == 0 && !_disposed && epoch == _connectionEpoch) {
        await Future<void>.delayed(_initDelay);
      }
    }
    return '';
  }

  bool _isValid0100Response(String raw) {
    final cleaned = ObdParser.cleanResponse(raw);
    if (cleaned.isEmpty ||
        cleaned.contains('NODATA') ||
        cleaned.contains('ERROR') ||
        cleaned.contains('UNABLETOCONNECT') ||
        cleaned.contains('CANERROR') ||
        cleaned.contains('?')) {
      return false;
    }
    return ObdParser.parseSupportedPids(raw, 0x00).isNotEmpty ||
        cleaned.contains('4100');
  }

  /// Re-applies the Honda Civic `var.2` init & protocol preference on an active link.
  Future<void> reinitializeProtocol() async {
    if (!connectionNotifier.value.isRealHardware || _isInitializing) return;
    await _initializeElm327(_connectionEpoch);
  }

  /// Honda Civic 8th Gen (`var.2`) CAN initialization & protocol fallback:
  /// `ATZ -> ATE0 -> ATL0 -> ATS0 -> ATH0 -> ATAT1 -> ATST96`
  /// then tries `ATSP6` -> `ATSP7` -> `ATSP0` (per [protocolPreferenceNotifier]),
  /// verifying each candidate with `0100`.
  Future<void> _initializeElm327(int epoch) async {
    _isInitializing = true;
    try {
      resetSessionStats();
      _rxBuffer.clear();

      for (final cmd in civicVar2InitSequence) {
        if (_disposed || epoch != _connectionEpoch) return;
        await _sendInitCommandWithRetry(
          cmd,
          timeout: cmd == 'ATZ' ? _atzTimeout : _initCmdTimeout,
          epoch: epoch,
        );
        if (cmd == 'ATZ' && !_disposed && epoch == _connectionEpoch) {
          await Future<void>.delayed(_atzSettleDelay);
        }
      }

      if (_disposed || epoch != _connectionEpoch) return;

      final candidates = protocolPreferenceNotifier.value.candidates;
      final supported = <int>{};
      String matchedProtocolCmd = candidates.first;
      bool ecuResponded = false;

      for (final protoCmd in candidates) {
        if (_disposed || epoch != _connectionEpoch) return;

        final cur = connectionNotifier.value;
        connectionNotifier.value = ObdConnectionStateInfo(
          mode: cur.mode,
          deviceName: cur.deviceName,
          deviceAddress: cur.deviceAddress,
          statusMessage: 'Trying $protoCmd...',
          protocol: protoCmd,
        );

        await sendReadOnlyCommand(
          protoCmd,
          timeout: _initCmdTimeout,
          postDelay: _initDelay,
        );

        final mask00 = await sendReadOnlyCommand(
          '0100',
          timeout: _protocolCheckTimeout,
          postDelay: _initDelay,
        );

        if (_isValid0100Response(mask00)) {
          supported.addAll(ObdParser.parseSupportedPids(mask00, 0x00));
          matchedProtocolCmd = protoCmd;
          ecuResponded = true;
          break;
        }
      }

      if (_disposed || epoch != _connectionEpoch) return;

      if (supported.contains(0x20)) {
        final mask20 = await sendReadOnlyCommand(
          '0120',
          timeout: _defaultCmdTimeout,
          postDelay: _initDelay,
        );
        supported.addAll(ObdParser.parseSupportedPids(mask20, 0x20));
      }

      if (supported.isNotEmpty) {
        supportedPidsNotifier.value = supported;
      }

      final protoRaw = await sendReadOnlyCommand(
        'ATDP',
        timeout: _initCmdTimeout,
        postDelay: _initDelay,
      );
      final protoDesc = ObdParser.cleanResponse(protoRaw)
          .replaceAll('AUTO,', '')
          .replaceAll('AUTO', '')
          .trim();

      if (_disposed || epoch != _connectionEpoch) return;

      final current = connectionNotifier.value;
      connectionNotifier.value = ObdConnectionStateInfo(
        mode: current.mode,
        deviceName: current.deviceName,
        deviceAddress: current.deviceAddress,
        statusMessage: ecuResponded
            ? 'OBD2 CONNECTED'
            : 'OBD2 CONNECTED (Waiting ECU)',
        protocol: protoDesc.isEmpty ? matchedProtocolCmd : protoDesc,
      );
    } finally {
      if (epoch == _connectionEpoch) {
        _isInitializing = false;
      }
    }
  }

  void _startPollingLoop(int epoch) {
    _pollTimer?.cancel();
    _pollCycle = 0;
    _pollTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (_isPolling || _isInitializing || _disposed) return;
      if (epoch != _connectionEpoch) {
        _pollTimer?.cancel();
        return;
      }
      _pollOnce();
    });
  }

  /// Executes a single resilient polling cycle.
  /// Any `NO DATA`, `?`, `STOPPED`, or timeout simply skips that PID without
  /// disconnecting the SPP/BLE socket.
  @visibleForTesting
  Future<void> pollOnceForTest() => _pollOnce();

  Future<void> _pollOnce() async {
    if (!connectionNotifier.value.isRealHardware || _isInitializing) return;
    _isPolling = true;
    try {
      final prev = telemetryNotifier.value;
      double? rpm = prev.rpm;
      double? speed = prev.speedKmh;
      double? load = prev.engineLoadPct;
      double? throttle = prev.throttlePct;
      double? coolant = prev.coolantC;
      double? iat = prev.iatC;
      double? maf = prev.mafGps;
      double? map = prev.mapKpa;
      double? voltage = prev.voltageV;
      double? stft = prev.stftPct;
      double? ltft = prev.ltftPct;
      double? timing = prev.timingAdvanceDeg;
      double? o2s1 = prev.o2B1S1V;
      double? o2s2 = prev.o2B1S2V;
      int? runTime = prev.runTimeSec;
      int? milDist = prev.milDistanceKm;
      int? clearDist = prev.sinceClearDistanceKm;

      Future<String> pollCmd(String cmd) => sendReadOnlyCommand(
            cmd,
            timeout: _pollCmdTimeout,
            postDelay: _pollDelay,
          );

      // Priority fast PIDs every cycle
      if (isPidSupported(0x0C)) {
        rpm = ObdParser.parseRpm(await pollCmd('010C')) ?? rpm;
      }
      if (isPidSupported(0x0D)) {
        speed = ObdParser.parseSpeed(await pollCmd('010D')) ?? speed;
      }
      if (isPidSupported(0x04)) {
        load = ObdParser.parseEngineLoad(await pollCmd('0104')) ?? load;
      }
      if (isPidSupported(0x11)) {
        throttle = ObdParser.parseThrottle(await pollCmd('0111')) ?? throttle;
      }

      // Medium PIDs rotated across cycles
      switch (_pollCycle % 4) {
        case 0:
          if (isPidSupported(0x05)) {
            coolant = ObdParser.parseCoolant(await pollCmd('0105')) ?? coolant;
          }
          if (isPidSupported(0x0F)) {
            iat = ObdParser.parseIat(await pollCmd('010F')) ?? iat;
          }
          break;
        case 1:
          if (isPidSupported(0x10)) {
            maf = ObdParser.parseMaf(await pollCmd('0110')) ?? maf;
          } else if (isPidSupported(0x0B)) {
            map = ObdParser.parseMap(await pollCmd('010B')) ?? map;
          }
          voltage = ObdParser.parseVoltage(await pollCmd('ATRV')) ?? voltage;
          break;
        case 2:
          if (isPidSupported(0x06)) {
            stft = ObdParser.parseFuelTrim(await pollCmd('0106'), 0x06) ?? stft;
          }
          if (isPidSupported(0x07)) {
            ltft = ObdParser.parseFuelTrim(await pollCmd('0107'), 0x07) ?? ltft;
          }
          break;
        case 3:
          if (isPidSupported(0x0E)) {
            timing =
                ObdParser.parseTimingAdvance(await pollCmd('010E')) ?? timing;
          }
          if (isPidSupported(0x14)) {
            o2s1 = ObdParser.parseO2Voltage(await pollCmd('0114'), 0x14) ?? o2s1;
          }
          if (isPidSupported(0x15)) {
            o2s2 = ObdParser.parseO2Voltage(await pollCmd('0115'), 0x15) ?? o2s2;
          }
          break;
      }

      // Slow counters every ~20 cycles
      if (_pollCycle % 20 == 0) {
        if (isPidSupported(0x1F)) {
          runTime =
              ObdParser.parseUint16(await pollCmd('011F'), 0x1F) ?? runTime;
        }
        if (isPidSupported(0x21)) {
          milDist =
              ObdParser.parseUint16(await pollCmd('0121'), 0x21) ?? milDist;
        }
        if (isPidSupported(0x31)) {
          clearDist =
              ObdParser.parseUint16(await pollCmd('0131'), 0x31) ?? clearDist;
        }
      }

      _pollCycle++;

      if (!connectionNotifier.value.isRealHardware || _disposed) return;

      final econ = ObdParser.calculateFuelEconomy(
        mafGps: maf,
        mapKpa: map,
        rpm: rpm,
        iatC: iat,
        speedKmh: speed ?? 0,
      );

      _pushSnapshot(
        TelemetrySnapshot(
          timestamp: DateTime.now(),
          rpm: rpm,
          speedKmh: speed,
          coolantC: coolant,
          iatC: iat,
          engineLoadPct: load,
          throttlePct: throttle,
          mafGps: maf,
          mapKpa: map,
          fuelLPer100Km: econ.lPer100Km,
          fuelKmPerL: econ.kmPerL,
          litersPerHour: econ.litersPerHour,
          voltageV: voltage,
          stftPct: stft,
          ltftPct: ltft,
          timingAdvanceDeg: timing,
          o2B1S1V: o2s1,
          o2B1S2V: o2s2,
          runTimeSec: runTime,
          milDistanceKm: milDist,
          sinceClearDistanceKm: clearDist,
        ),
      );
    } finally {
      _isPolling = false;
    }
  }

  /// Strictly READ-ONLY diagnostic scan: Modes 03, 07, 0A, 02, 01 01, 09.
  Future<DiagnosticScanResult> runReadOnlyDiagnosticScan() async {
    if (connectionNotifier.value.mode == ObdConnectionMode.demo) {
      final result = _simulator.demoDiagnosticScan();
      activeDtcCount = result.totalCount;
      return result;
    }
    if (!connectionNotifier.value.isRealHardware) {
      return DiagnosticScanResult(scannedAt: DateTime.now());
    }

    final storedRaw = await sendReadOnlyCommand('03', postDelay: _pollDelay);
    final pendingRaw = await sendReadOnlyCommand('07', postDelay: _pollDelay);
    final permanentRaw = await sendReadOnlyCommand('0A', postDelay: _pollDelay);

    final ffDtc = await sendReadOnlyCommand('020200', postDelay: _pollDelay);
    final ffRpm = await sendReadOnlyCommand('020C00', postDelay: _pollDelay);
    final ffSpeed = await sendReadOnlyCommand('020D00', postDelay: _pollDelay);
    final ffCoolant = await sendReadOnlyCommand('020500', postDelay: _pollDelay);
    final ffLoad = await sendReadOnlyCommand('020400', postDelay: _pollDelay);

    final readinessRaw = await sendReadOnlyCommand('0101', postDelay: _pollDelay);

    final vinRaw = await sendReadOnlyCommand('0902', postDelay: _pollDelay);
    final calRaw = await sendReadOnlyCommand('0904', postDelay: _pollDelay);
    final cvnRaw = await sendReadOnlyCommand('0906', postDelay: _pollDelay);
    final protoRaw = await sendReadOnlyCommand('ATDP', postDelay: _pollDelay);

    final stored = ObdParser.parseDtcs(storedRaw, DtcCategory.stored);
    final pending = ObdParser.parseDtcs(pendingRaw, DtcCategory.pending);
    final permanent = ObdParser.parseDtcs(permanentRaw, DtcCategory.permanent);

    final result = DiagnosticScanResult(
      storedDtcs: stored,
      pendingDtcs: pending,
      permanentDtcs: permanent,
      freezeFrame: ObdParser.parseFreezeFrame(
        dtcRaw: ffDtc,
        rpmRaw: ffRpm,
        speedRaw: ffSpeed,
        coolantRaw: ffCoolant,
        loadRaw: ffLoad,
      ),
      readinessMonitors: ObdParser.parseReadinessMonitors(readinessRaw),
      vehicleInfo: VehicleInfo(
        vin: ObdParser.parseVehicleInfoVin(vinRaw),
        calibrationId: ObdParser.parseCalibrationId(calRaw),
        cvn: ObdParser.parseCvn(cvnRaw),
        protocol: ObdParser.cleanResponse(protoRaw).isEmpty
            ? protocolPreferenceNotifier.value.shortLabel
            : ObdParser.cleanResponse(protoRaw),
      ),
      scannedAt: DateTime.now(),
    );
    activeDtcCount = result.totalCount;
    return result;
  }

  /// Strictly READ-ONLY Mode `$06` pre-CEL monitor query.
  Future<List<Mode06TestResult>> readMode06Results() async {
    if (connectionNotifier.value.mode == ObdConnectionMode.demo) {
      return _simulator.demoMode06Results();
    }
    if (!connectionNotifier.value.isRealHardware) {
      return const [];
    }

    const mids = [
      '0601', '0602', '0621', '0631', '063B',
      '06A1', '06A2', '06A3', '06A4', '06A5',
    ];
    final collected = <Mode06TestResult>[];
    for (final cmd in mids) {
      final raw = await sendReadOnlyCommand(
        cmd,
        timeout: const Duration(milliseconds: 2500),
        postDelay: _pollDelay,
      );
      collected.addAll(ObdParser.parseMode06Results(raw));
    }
    return collected;
  }

  void _pushSnapshot(TelemetrySnapshot snap) {
    if (_disposed) return;

    // Update Min/Avg/Max stats for all live sensors
    for (final key in const [
      'rpm', 'speed', 'coolant', 'iat', 'load', 'throttle', 'fuel', 'kmpl',
      'voltage', 'stft', 'ltft', 'timing', 'o2s1', 'o2s2', 'runtime',
      'milDist', 'clearDist',
    ]) {
      final val = snap.valueForKey(key);
      if (val != null) {
        (sessionStats[key] ??= SensorStat()).update(val);
      }
    }

    // Battery cranking drop & alternator average tracking
    if (snap.voltageV != null) {
      if ((snap.rpm ?? 0) < 400) {
        if (minCrankingVoltage == null || snap.voltageV! < minCrankingVoltage!) {
          minCrankingVoltage = snap.voltageV;
        }
      } else {
        _runningVoltSum += snap.voltageV!;
        _runningVoltCount++;
      }
    }

    // Maintain fixed-size chart buffer (<= 50 points for 2GB RAM head units)
    chartHistory.add(snap);
    if (chartHistory.length > maxChartPoints) {
      chartHistory.removeAt(0);
    }

    telemetryNotifier.value = snap;
    if (!_telemetryController.isClosed) {
      _telemetryController.add(snap);
    }
  }

  void resetSessionStats() {
    for (final stat in sessionStats.values) {
      stat.reset();
    }
    chartHistory.clear();
    minCrankingVoltage = null;
    _runningVoltSum = 0;
    _runningVoltCount = 0;
  }

  void _handleUnexpectedDisconnect(int epoch) {
    if (_userDisconnected || _disposed || _lastDevice == null) return;
    if (epoch != _connectionEpoch) return;

    _connectionEpoch++;
    _pollTimer?.cancel();
    _pollTimer = null;
    _isInitializing = false;
    _isPolling = false;

    final pending = _pendingCompleter;
    if (pending != null && !pending.isCompleted) {
      pending.complete('');
    }
    _pendingCompleter = null;
    _rxBuffer.clear();

    if (_reconnectAttempts >= _maxReconnectAttempts) {
      connectionNotifier.value = ObdConnectionStateInfo(
        mode: ObdConnectionMode.disconnected,
        deviceName: _lastDevice!.name,
        deviceAddress: _lastDevice!.address,
        statusMessage: 'Connection lost — tap to reconnect',
      );
      return;
    }

    final delay = backoffForAttempt(_reconnectAttempts);
    _reconnectAttempts++;
    connectionNotifier.value = ObdConnectionStateInfo(
      mode: ObdConnectionMode.disconnected,
      deviceName: _lastDevice!.name,
      deviceAddress: _lastDevice!.address,
      statusMessage: 'Reconnecting in ${delay.inSeconds}s...',
    );

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      if (_userDisconnected || _disposed || _lastDevice == null) return;
      if (_testTransport != null) {
        connectTestTransport(
          deviceName: _lastDevice!.name,
          deviceAddress: _lastDevice!.address,
        );
      } else if (_lastDevice!.isBle) {
        connectBle(_lastDevice!);
      } else {
        connectClassic(_lastDevice!);
      }
    });
  }

  Future<void> _stopAllTransports({required bool markUserDisconnected}) async {
    _connectionEpoch++;
    _userDisconnected = markUserDisconnected;
    _isInitializing = false;
    _isPolling = false;

    _demoTimer?.cancel();
    _pollTimer?.cancel();
    _reconnectTimer?.cancel();
    _demoTimer = null;
    _pollTimer = null;
    _reconnectTimer = null;

    final pending = _pendingCompleter;
    if (pending != null && !pending.isCompleted) {
      pending.complete('');
    }
    _pendingCompleter = null;
    _rxBuffer.clear();

    await _classicDataSub?.cancel();
    await _classicConnSub?.cancel();
    _classicDataSub = null;
    _classicConnSub = null;

    await _bleNotifySub?.cancel();
    await _bleConnSub?.cancel();
    _bleNotifySub = null;
    _bleConnSub = null;

    await _testDataSub?.cancel();
    await _testDisconnectSub?.cancel();
    _testDataSub = null;
    _testDisconnectSub = null;

    if (_testTransport == null) {
      try {
        await _classic.disconnect();
      } catch (_) {}
    } else if (markUserDisconnected) {
      try {
        await _testTransport.close();
      } catch (_) {}
    }

    if (_bleDevice != null) {
      try {
        await _bleDevice!.disconnect();
      } catch (_) {}
      _bleDevice = null;
      _bleNotifyChar = null;
      _bleWriteChar = null;
    }
  }

  void dispose() {
    _disposed = true;
    _stopAllTransports(markUserDisconnected: true);
    telemetryNotifier.dispose();
    connectionNotifier.dispose();
    supportedPidsNotifier.dispose();
    protocolPreferenceNotifier.dispose();
    _telemetryController.close();
  }
}
