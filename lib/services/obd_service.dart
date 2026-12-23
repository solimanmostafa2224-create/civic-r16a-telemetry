import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' as fbp;
import 'package:flutter_bluetooth_classic_serial/flutter_bluetooth_classic.dart'
    as fbc;
import 'package:shared_preferences/shared_preferences.dart';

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
        return 'Auto (Cached → ATSP6 → ATSP7 → ATSP0)';
      case ObdProtocolPreference.can11BitAtsp6:
        return 'CAN 11-bit 500k (ATSP6)';
      case ObdProtocolPreference.can29BitAtsp7:
        return 'CAN 29-bit 500k (ATSP7)';
    }
  }

  List<String> candidates({String? cachedProtocol}) {
    switch (this) {
      case ObdProtocolPreference.auto:
        if (cachedProtocol == 'ATSP7') {
          return const ['ATSP7', 'ATSP6', 'ATSP0'];
        }
        return const ['ATSP6', 'ATSP7', 'ATSP0'];
      case ObdProtocolPreference.can11BitAtsp6:
        return const ['ATSP6'];
      case ObdProtocolPreference.can29BitAtsp7:
        return const ['ATSP7'];
    }
  }
}

/// ELM327 response timeout tuning sent after protocol lock (`ATAT2` + `ATSTxx`).
enum ObdTimingMode {
  fastAtst19,
  balancedAtst20,
  safeAtst40,
}

extension ObdTimingModeX on ObdTimingMode {
  String get command {
    switch (this) {
      case ObdTimingMode.fastAtst19:
        return 'ATST19';
      case ObdTimingMode.balancedAtst20:
        return 'ATST20';
      case ObdTimingMode.safeAtst40:
        return 'ATST40';
    }
  }

  String get label {
    switch (this) {
      case ObdTimingMode.fastAtst19:
        return 'Fast (ATST19)';
      case ObdTimingMode.balancedAtst20:
        return 'Balanced (ATST20)';
      case ObdTimingMode.safeAtst40:
        return 'Safe (ATST40)';
    }
  }

  String get approxTimeoutLabel {
    switch (this) {
      case ObdTimingMode.fastAtst19:
        return '~100ms timeout';
      case ObdTimingMode.balancedAtst20:
        return '~128ms timeout';
      case ObdTimingMode.safeAtst40:
        return '~256ms timeout';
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
/// protocol caching, `ATWS` warm start, Multi-PID batching, and fallback.
@visibleForTesting
abstract class ObdTestTransport {
  Stream<String> get onData;
  Stream<void> get onDisconnected;
  Future<void> write(String payload);
  Future<void> close();
}

/// Dual-mode strictly READ-ONLY OBD2 manager tuned for maximum RPM polling speed
/// on **2009/2010 Honda Civic 1.6L R16A** + **Vgate iCar2 BT3.0 (`V-LINK`)**.
///
/// All outgoing commands pass through [ObdCommandGuard.assertReadOnly].
class ObdService {
  static const int maxChartPoints = 50;
  static const int _maxReconnectAttempts = 5;
  static const String _kCachedProtocolPrefKey = 'civic_last_working_protocol';

  /// Reconnect backoff schedule (seconds) for genuine SPP/BLE socket drops.
  static const List<int> reconnectBackoffSeconds = [3, 5, 10];

  /// Inter-command pacing ONLY during ELM327 initialization.
  static const Duration _initInterCommandDelay = Duration(milliseconds: 100);
  static const Duration _atzTimeout = Duration(milliseconds: 5000);
  static const Duration _atwsTimeout = Duration(milliseconds: 2500);
  static const Duration _initCmdTimeout = Duration(milliseconds: 2500);
  static const Duration _protocolCheckTimeout = Duration(milliseconds: 3500);
  static const Duration _defaultCmdTimeout = Duration(milliseconds: 3000);
  static const Duration _pollCmdTimeout = Duration(milliseconds: 2000);
  static const Duration _sppHandshakeTimeout = Duration(seconds: 12);
  static const Duration _sppStreamReadyDelay = Duration(milliseconds: 300);

  static const int _slowTierIntervalCycles = 10;
  static const int _counterTierIntervalCycles = 50;

  static const List<String> _baseSetupSequence = [
    'ATE0',
    'ATL0',
    'ATS0',
    'ATH0',
  ];

  final fbc.FlutterBluetoothClassic? _classicOverride;
  fbc.FlutterBluetoothClassic? _classicLazy;
  fbc.FlutterBluetoothClassic get _classic =>
      _classicOverride ?? (_classicLazy ??= fbc.FlutterBluetoothClassic());

  final ObdDemoSimulator _simulator = ObdDemoSimulator();
  final ObdTestTransport? _testTransport;
  final Duration _initDelay;
  final Duration _atzSettleDelay;
  final Future<String?> Function()? _loadCachedProtocolOverride;
  final Future<void> Function(String)? _saveCachedProtocolOverride;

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
  final ValueNotifier<ObdTimingMode> timingModeNotifier =
      ValueNotifier<ObdTimingMode>(ObdTimingMode.fastAtst19);
  final ValueNotifier<bool> multiPidActiveNotifier = ValueNotifier<bool>(false);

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
  Timer? _reconnectTimer;
  bool _isPollingLoopRunning = false;
  bool _isInitializing = false;
  bool _useMultiPidBatch = false;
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
    @visibleForTesting this._loadCachedProtocolOverride,
    @visibleForTesting this._saveCachedProtocolOverride,
  })  : _classicOverride = classic,
        _initDelay = initInterCommandDelay ?? _initInterCommandDelay,
        _atzSettleDelay = atzSettleDelay ?? const Duration(milliseconds: 350);

  bool get isMultiPidActive => _useMultiPidBatch;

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

  /// Updates the ELM327 response timeout mode (`ATST19`, `ATST20`, or `ATST40`).
  void setTimingMode(ObdTimingMode mode) {
    timingModeNotifier.value = mode;
  }

  Future<String?> _loadCachedProtocol() async {
    if (_loadCachedProtocolOverride != null) {
      return _loadCachedProtocolOverride();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final val = prefs.getString(_kCachedProtocolPrefKey);
      if (val == 'ATSP6' || val == 'ATSP7') return val;
    } catch (_) {}
    return null;
  }

  Future<void> _saveCachedProtocol(String protocolCmd) async {
    if (protocolCmd != 'ATSP6' && protocolCmd != 'ATSP7') return;
    if (_saveCachedProtocolOverride != null) {
      await _saveCachedProtocolOverride(protocolCmd);
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kCachedProtocolPrefKey, protocolCmd);
    } catch (_) {}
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
    multiPidActiveNotifier.value = false;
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
      multiPidActiveNotifier.value = false;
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

  /// Attaches an injected [ObdTestTransport] and runs Civic fast initialization.
  @visibleForTesting
  Future<bool> connectTestTransport({
    String deviceName = 'V-LINK (Test)',
    String deviceAddress = '00:11:22:33:44:55',
    bool startPolling = true,
    bool isReconnect = false,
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
      statusMessage: isReconnect ? 'Fast Reconnecting...' : 'Initializing Civic CAN...',
    );

    await _initializeElm327(epoch, isReconnect: isReconnect);
    if (epoch != _connectionEpoch || _disposed) return false;
    _reconnectAttempts = 0;
    if (startPolling) {
      _startPollingLoop(epoch);
    }
    return true;
  }

  /// Connects to a paired Classic SPP ELM327 / Vgate iCar2 (`V-LINK`) adapter.
  Future<bool> connectClassic(
    ObdDeviceDescriptor device, {
    bool isReconnect = false,
  }) async {
    await _stopAllTransports(markUserDisconnected: false);
    final epoch = _connectionEpoch;
    _lastDevice = device;
    _userDisconnected = false;

    connectionNotifier.value = ObdConnectionStateInfo(
      mode: ObdConnectionMode.connecting,
      deviceName: device.name,
      deviceAddress: device.address,
      statusMessage: isReconnect ? 'Fast Reconnecting SPP...' : 'Connecting SPP...',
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

      // Allow native ConnectTask to assign inputStream/outputStream & start readData().
      await Future<void>.delayed(_sppStreamReadyDelay);
      if (epoch != _connectionEpoch || _disposed) return false;

      connectionNotifier.value = ObdConnectionStateInfo(
        mode: ObdConnectionMode.classicSpp,
        deviceName: device.name,
        deviceAddress: device.address,
        statusMessage: 'Initializing Civic CAN...',
      );

      await _initializeElm327(epoch, isReconnect: isReconnect);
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
  Future<bool> connectBle(
    ObdDeviceDescriptor device, {
    bool isReconnect = false,
  }) async {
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
      statusMessage: isReconnect ? 'Fast Reconnecting BLE...' : 'Connecting BLE...',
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

      await _initializeElm327(epoch, isReconnect: isReconnect);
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
  /// During live polling [postDelay] is [Duration.zero], so the next command fires
  /// immediately upon receiving `>`. Timeouts and `NO DATA` / `?` / `STOPPED` never
  /// disconnect the Bluetooth socket; only genuine I/O write errors do.
  Future<String> sendReadOnlyCommand(
    String rawCommand, {
    Duration? timeout,
    Duration postDelay = Duration.zero,
  }) {
    final safeCommand = ObdCommandGuard.assertReadOnly(rawCommand);
    final effectiveTimeout = timeout ??
        (safeCommand == 'ATZ'
            ? _atzTimeout
            : safeCommand == 'ATWS'
                ? _atwsTimeout
                : _defaultCmdTimeout);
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

  Future<String> _sendInitCommandWithRetry(
    String cmd, {
    required Duration timeout,
    required int epoch,
    int maxAttempts = 2,
  }) async {
    for (int attempt = 0; attempt < maxAttempts; attempt++) {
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
      if (attempt + 1 < maxAttempts && !_disposed && epoch == _connectionEpoch) {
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

  /// Re-applies Civic CAN init & protocol preference on an active link.
  Future<void> reinitializeProtocol() async {
    if (!connectionNotifier.value.isRealHardware || _isInitializing) return;
    await _initializeElm327(_connectionEpoch, isReconnect: true);
  }

  /// Applies `ATAT2` + selected `ATSTxx` timing immediately when connected.
  Future<void> applyTimingModeLive() async {
    if (!connectionNotifier.value.isRealHardware || _isInitializing) return;
    await sendReadOnlyCommand('ATAT2', timeout: _initCmdTimeout);
    await sendReadOnlyCommand(
      timingModeNotifier.value.command,
      timeout: _initCmdTimeout,
    );
  }

  /// Fast Civic R16A CAN Initialization:
  /// 1. On reconnect: tries `ATWS` (Warm Start) first; falls back to `ATZ` if it fails.
  /// 2. `ATE0 → ATL0 → ATS0 → ATH0` with `100ms` init-only pacing.
  /// 3. Applies cached protocol (`ATSP6` / `ATSP7`) directly before fallback search.
  /// 4. After protocol lock: sends `ATAT2` + active `ATSTxx` (`ATST19` default).
  /// 5. Probes CAN Multi-PID (`010C0D11`); falls back to single-frame `1` suffix if unsupported.
  Future<void> _initializeElm327(int epoch, {required bool isReconnect}) async {
    _isInitializing = true;
    try {
      resetSessionStats();
      _rxBuffer.clear();
      _useMultiPidBatch = false;
      multiPidActiveNotifier.value = false;

      bool warmStarted = false;
      if (isReconnect) {
        final wsRaw = await _sendInitCommandWithRetry(
          'ATWS',
          timeout: _atwsTimeout,
          epoch: epoch,
          maxAttempts: 1,
        );
        warmStarted = wsRaw.toUpperCase().contains('ELM') ||
            wsRaw.toUpperCase().contains('>');
      }

      if (!warmStarted) {
        if (_disposed || epoch != _connectionEpoch) return;
        await _sendInitCommandWithRetry(
          'ATZ',
          timeout: _atzTimeout,
          epoch: epoch,
        );
        if (!_disposed && epoch == _connectionEpoch) {
          await Future<void>.delayed(_atzSettleDelay);
        }
      }

      for (final cmd in _baseSetupSequence) {
        if (_disposed || epoch != _connectionEpoch) return;
        await _sendInitCommandWithRetry(
          cmd,
          timeout: _initCmdTimeout,
          epoch: epoch,
        );
      }

      if (_disposed || epoch != _connectionEpoch) return;

      final cachedProto = await _loadCachedProtocol();
      final candidates = protocolPreferenceNotifier.value.candidates(
        cachedProtocol: cachedProto,
      );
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
          if (protoCmd == 'ATSP6' || protoCmd == 'ATSP7') {
            await _saveCachedProtocol(protoCmd);
          }
          break;
        }
      }

      if (_disposed || epoch != _connectionEpoch) return;

      // Aggressive adaptive timing + user-selected ATST timeout AFTER protocol lock
      await sendReadOnlyCommand(
        'ATAT2',
        timeout: _initCmdTimeout,
        postDelay: _initDelay,
      );
      await sendReadOnlyCommand(
        timingModeNotifier.value.command,
        timeout: _initCmdTimeout,
        postDelay: _initDelay,
      );

      if (_disposed || epoch != _connectionEpoch) return;

      // Probe CAN Multi-PID support once (`010C0D11`: RPM + Speed + Throttle)
      final multiProbeRaw = await sendReadOnlyCommand(
        '010C0D11',
        timeout: _initCmdTimeout,
        postDelay: _initDelay,
      );
      final multiProbe = ObdParser.parseMultiPid010C0D11(multiProbeRaw);
      _useMultiPidBatch = multiProbe != null;
      multiPidActiveNotifier.value = _useMultiPidBatch;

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

  /// Continuous zero-delay live polling loop: sends next command immediately on `>`.
  void _startPollingLoop(int epoch) {
    _pollCycle = 0;
    if (_isPollingLoopRunning) return;
    _isPollingLoopRunning = true;

    () async {
      try {
        while (!_disposed &&
            epoch == _connectionEpoch &&
            connectionNotifier.value.isRealHardware) {
          if (_isInitializing) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            continue;
          }
          await _pollOnce();
          // Yield to Flutter UI event loop so gauges paint smoothly at 60fps.
          await Future<void>.delayed(Duration.zero);
        }
      } finally {
        _isPollingLoopRunning = false;
      }
    }();
  }

  /// Executes a single priority-tiered zero-delay polling cycle.
  /// - Fast tier (every cycle): RPM, Speed, Throttle (`010C0D11` batch OR `010C1`/`010D1`/`01111`).
  /// - Slow tier (every 10 cycles / ~2.5s): Coolant (`01051`), IAT (`010F1`), Voltage (`ATRV`), + secondary PIDs.
  @visibleForTesting
  Future<void> pollOnceForTest() => _pollOnce();

  Future<void> _pollOnce() async {
    if (!connectionNotifier.value.isRealHardware || _isInitializing) return;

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

    Future<String> fastCmd(String cmd) =>
        sendReadOnlyCommand(cmd, timeout: _pollCmdTimeout);

    // ─── FAST TIER (Every cycle, zero artificial delay) ───
    if (_useMultiPidBatch) {
      final raw = await fastCmd('010C0D11');
      final batch = ObdParser.parseMultiPid010C0D11(raw);
      if (batch != null) {
        rpm = batch.rpm ?? rpm;
        speed = batch.speedKmh ?? speed;
        throttle = batch.throttlePct ?? throttle;
      }
    } else {
      if (isPidSupported(0x0C)) {
        rpm = ObdParser.parseRpm(await fastCmd('010C1')) ?? rpm;
      }
      if (isPidSupported(0x0D)) {
        speed = ObdParser.parseSpeed(await fastCmd('010D1')) ?? speed;
      }
      if (isPidSupported(0x11)) {
        throttle = ObdParser.parseThrottle(await fastCmd('01111')) ?? throttle;
      }
    }

    // ─── SLOW TIER (Every 10 cycles / ~2.5s) ───
    if (_pollCycle % _slowTierIntervalCycles == 0) {
      if (isPidSupported(0x05)) {
        coolant = ObdParser.parseCoolant(await fastCmd('01051')) ?? coolant;
      }
      if (isPidSupported(0x0F)) {
        iat = ObdParser.parseIat(await fastCmd('010F1')) ?? iat;
      }
      voltage = ObdParser.parseVoltage(await fastCmd('ATRV')) ?? voltage;

      final secondaryBucket = (_pollCycle ~/ _slowTierIntervalCycles) % 4;
      switch (secondaryBucket) {
        case 0:
          if (isPidSupported(0x04)) {
            load = ObdParser.parseEngineLoad(await fastCmd('01041')) ?? load;
          }
          break;
        case 1:
          if (isPidSupported(0x10)) {
            maf = ObdParser.parseMaf(await fastCmd('01101')) ?? maf;
          } else if (isPidSupported(0x0B)) {
            map = ObdParser.parseMap(await fastCmd('010B1')) ?? map;
          }
          break;
        case 2:
          if (isPidSupported(0x06)) {
            stft = ObdParser.parseFuelTrim(await fastCmd('01061'), 0x06) ?? stft;
          }
          if (isPidSupported(0x07)) {
            ltft = ObdParser.parseFuelTrim(await fastCmd('01071'), 0x07) ?? ltft;
          }
          break;
        case 3:
          if (isPidSupported(0x0E)) {
            timing =
                ObdParser.parseTimingAdvance(await fastCmd('010E1')) ?? timing;
          }
          if (isPidSupported(0x14)) {
            o2s1 =
                ObdParser.parseO2Voltage(await fastCmd('01141'), 0x14) ?? o2s1;
          }
          if (isPidSupported(0x15)) {
            o2s2 =
                ObdParser.parseO2Voltage(await fastCmd('01151'), 0x15) ?? o2s2;
          }
          break;
      }
    }

    // ─── COUNTER TIER (Every 50 cycles) ───
    if (_pollCycle % _counterTierIntervalCycles == 0) {
      if (isPidSupported(0x1F)) {
        runTime = ObdParser.parseUint16(await fastCmd('011F1'), 0x1F) ?? runTime;
      }
      if (isPidSupported(0x21)) {
        milDist = ObdParser.parseUint16(await fastCmd('01211'), 0x21) ?? milDist;
      }
      if (isPidSupported(0x31)) {
        clearDist =
            ObdParser.parseUint16(await fastCmd('01311'), 0x31) ?? clearDist;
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

    final storedRaw = await sendReadOnlyCommand('03');
    final pendingRaw = await sendReadOnlyCommand('07');
    final permanentRaw = await sendReadOnlyCommand('0A');

    final ffDtc = await sendReadOnlyCommand('020200');
    final ffRpm = await sendReadOnlyCommand('020C00');
    final ffSpeed = await sendReadOnlyCommand('020D00');
    final ffCoolant = await sendReadOnlyCommand('020500');
    final ffLoad = await sendReadOnlyCommand('020400');

    final readinessRaw = await sendReadOnlyCommand('0101');

    final vinRaw = await sendReadOnlyCommand('0902');
    final calRaw = await sendReadOnlyCommand('0904');
    final cvnRaw = await sendReadOnlyCommand('0906');
    final protoRaw = await sendReadOnlyCommand('ATDP');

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
      );
      collected.addAll(ObdParser.parseMode06Results(raw));
    }
    return collected;
  }

  void _pushSnapshot(TelemetrySnapshot snap) {
    if (_disposed) return;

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
    _isInitializing = false;
    _isPollingLoopRunning = false;
    multiPidActiveNotifier.value = false;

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
          isReconnect: true,
        );
      } else if (_lastDevice!.isBle) {
        connectBle(_lastDevice!, isReconnect: true);
      } else {
        connectClassic(_lastDevice!, isReconnect: true);
      }
    });
  }

  Future<void> _stopAllTransports({required bool markUserDisconnected}) async {
    _connectionEpoch++;
    _userDisconnected = markUserDisconnected;
    _isInitializing = false;
    _isPollingLoopRunning = false;

    _demoTimer?.cancel();
    _reconnectTimer?.cancel();
    _demoTimer = null;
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
    timingModeNotifier.dispose();
    multiPidActiveNotifier.dispose();
    _telemetryController.close();
  }
}
