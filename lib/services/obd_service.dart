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

/// Dual-mode strictly READ-ONLY OBD2 manager.
///
/// Supports BOTH Bluetooth Classic (SPP) and Bluetooth Low Energy (BLE)
/// strictly over data profiles (never touches A2DP / HFP audio focus).
/// All outgoing commands pass through [ObdCommandGuard.assertReadOnly].
class ObdService {
  static const int maxChartPoints = 50;
  static const int _maxReconnectAttempts = 5;

  final fbc.FlutterBluetoothClassic _classic = fbc.FlutterBluetoothClassic();
  final ObdDemoSimulator _simulator = ObdDemoSimulator();

  final ValueNotifier<TelemetrySnapshot> telemetryNotifier =
      ValueNotifier<TelemetrySnapshot>(TelemetrySnapshot.empty());
  final ValueNotifier<ObdConnectionStateInfo> connectionNotifier =
      ValueNotifier<ObdConnectionStateInfo>(
    const ObdConnectionStateInfo(mode: ObdConnectionMode.disconnected),
  );
  final ValueNotifier<Set<int>> supportedPidsNotifier =
      ValueNotifier<Set<int>>(_defaultAllCivicPids);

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

  // Response accumulation & command serialization
  final StringBuffer _rxBuffer = StringBuffer();
  Completer<String>? _pendingCompleter;
  Future<void> _commandChain = Future.value();

  // Polling & reconnect
  Timer? _demoTimer;
  Timer? _pollTimer;
  Timer? _reconnectTimer;
  bool _isPolling = false;
  int _pollCycle = 0;
  int _reconnectAttempts = 0;
  bool _userDisconnected = true;
  ObdDeviceDescriptor? _lastDevice;
  bool _disposed = false;

  static const Set<int> _defaultAllCivicPids = {
    0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E,
    0x0F, 0x10, 0x11, 0x14, 0x15, 0x1F, 0x21, 0x31,
  };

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

  /// Connects to a paired Classic SPP ELM327 / Vgate iCar2 adapter.
  Future<bool> connectClassic(ObdDeviceDescriptor device) async {
    await _stopAllTransports(markUserDisconnected: false);
    _lastDevice = device;
    _userDisconnected = false;

    connectionNotifier.value = ObdConnectionStateInfo(
      mode: ObdConnectionMode.connecting,
      deviceName: device.name,
      deviceAddress: device.address,
      statusMessage: 'Connecting SPP...',
    );

    try {
      _classicDataSub?.cancel();
      _classicDataSub = _classic.onDataReceived.listen((event) {
        _onRawChunk(utf8.decode(event.data, allowMalformed: true));
      });

      _classicConnSub?.cancel();
      _classicConnSub = _classic.onConnectionChanged.listen((state) {
        if (!state.isConnected &&
            connectionNotifier.value.mode == ObdConnectionMode.classicSpp) {
          _handleUnexpectedDisconnect();
        }
      });

      final ok = await _classic.connect(device.address);
      if (!ok) {
        await disconnect();
        return false;
      }

      connectionNotifier.value = ObdConnectionStateInfo(
        mode: ObdConnectionMode.classicSpp,
        deviceName: device.name,
        deviceAddress: device.address,
        statusMessage: 'Initializing ELM327...',
      );

      await _initializeElm327();
      _reconnectAttempts = 0;
      _startPollingLoop();
      return true;
    } catch (e) {
      connectionNotifier.value = ObdConnectionStateInfo(
        mode: ObdConnectionMode.disconnected,
        statusMessage: 'SPP failed: $e',
      );
      return false;
    }
  }

  /// Connects to a BLE ELM327 / Vgate iCar2 adapter (strictly data GATT only).
  Future<bool> connectBle(ObdDeviceDescriptor device) async {
    await _stopAllTransports(markUserDisconnected: false);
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
      _bleDevice = bleDev;

      _bleConnSub?.cancel();
      _bleConnSub = bleDev.connectionState.listen((state) {
        if (state == fbp.BluetoothConnectionState.disconnected &&
            connectionNotifier.value.mode == ObdConnectionMode.ble) {
          _handleUnexpectedDisconnect();
        }
      });

      final services = await bleDev.discoverServices();
      final matched = _findElmBleCharacteristics(services);
      if (matched == null) {
        await bleDev.disconnect();
        connectionNotifier.value = const ObdConnectionStateInfo(
          mode: ObdConnectionMode.disconnected,
          statusMessage: 'No compatible ELM327 GATT service found',
        );
        return false;
      }

      _bleNotifyChar = matched.notify;
      _bleWriteChar = matched.write;

      await _bleNotifyChar!.setNotifyValue(true);
      _bleNotifySub?.cancel();
      _bleNotifySub = _bleNotifyChar!.onValueReceived.listen((bytes) {
        _onRawChunk(utf8.decode(bytes, allowMalformed: true));
      });

      connectionNotifier.value = ObdConnectionStateInfo(
        mode: ObdConnectionMode.ble,
        deviceName: device.name,
        deviceAddress: device.address,
        statusMessage: 'Initializing ELM327...',
      );

      await _initializeElm327();
      _reconnectAttempts = 0;
      _startPollingLoop();
      return true;
    } catch (e) {
      connectionNotifier.value = ObdConnectionStateInfo(
        mode: ObdConnectionMode.disconnected,
        statusMessage: 'BLE failed: $e',
      );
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

  /// Sends a strictly validated READ-ONLY command and waits for ELM327 `>`.
  Future<String> sendReadOnlyCommand(
    String rawCommand, {
    Duration timeout = const Duration(seconds: 3),
  }) {
    // Hard safety guard before queuing or transmitting anything!
    final safeCommand = ObdCommandGuard.assertReadOnly(rawCommand);

    final completer = Completer<String>();
    _commandChain = _commandChain.then((_) async {
      if (_disposed) {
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
      _pendingCompleter = Completer<String>();

      try {
        final payload = '$safeCommand\r';
        if (mode == ObdConnectionMode.classicSpp) {
          await _classic.sendString(payload);
        } else if (mode == ObdConnectionMode.ble && _bleWriteChar != null) {
          final bytes = utf8.encode(payload);
          await _bleWriteChar!.write(
            bytes,
            withoutResponse: _bleWriteChar!.properties.writeWithoutResponse &&
                !_bleWriteChar!.properties.write,
          );
        }

        final response = await _pendingCompleter!.future.timeout(
          timeout,
          onTimeout: () => _rxBuffer.toString(),
        );
        completer.complete(response);
      } catch (e) {
        completer.complete('');
      } finally {
        _pendingCompleter = null;
      }
    });

    return completer.future;
  }

  void _onRawChunk(String chunk) {
    _rxBuffer.write(chunk);
    if (chunk.contains('>')) {
      final full = _rxBuffer.toString();
      _rxBuffer.clear();
      if (_pendingCompleter != null && !_pendingCompleter!.isCompleted) {
        _pendingCompleter!.complete(full);
      }
    }
  }

  Future<void> _initializeElm327() async {
    resetSessionStats();
    const initSequence = ['ATZ', 'ATE0', 'ATL0', 'ATS0', 'ATH0', 'ATSP0'];
    for (final cmd in initSequence) {
      await sendReadOnlyCommand(
        cmd,
        timeout: Duration(milliseconds: cmd == 'ATZ' ? 2500 : 1200),
      );
      if (cmd == 'ATZ') {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }

    final protoRaw = await sendReadOnlyCommand('ATDP');
    final proto = ObdParser.cleanResponse(protoRaw);

    // Query supported PID bitmasks (01 00 & 01 20) to auto-hide unsupported PIDs
    final supported = <int>{};
    final mask00 = await sendReadOnlyCommand('01 00', timeout: const Duration(seconds: 4));
    supported.addAll(ObdParser.parseSupportedPids(mask00, 0x00));
    if (supported.contains(0x20)) {
      final mask20 = await sendReadOnlyCommand('01 20');
      supported.addAll(ObdParser.parseSupportedPids(mask20, 0x20));
    }

    if (supported.isNotEmpty) {
      supportedPidsNotifier.value = supported;
    }

    final current = connectionNotifier.value;
    connectionNotifier.value = ObdConnectionStateInfo(
      mode: current.mode,
      deviceName: current.deviceName,
      deviceAddress: current.deviceAddress,
      statusMessage: 'OBD2 CONNECTED',
      protocol: proto.isEmpty ? 'AUTO' : proto,
    );
  }

  void _startPollingLoop() {
    _pollTimer?.cancel();
    _pollCycle = 0;
    _pollTimer = Timer.periodic(const Duration(milliseconds: 350), (_) {
      if (_isPolling || _disposed) return;
      _pollOnce();
    });
  }

  Future<void> _pollOnce() async {
    if (!connectionNotifier.value.isRealHardware) return;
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

      // Priority fast PIDs every cycle
      if (isPidSupported(0x0C)) {
        rpm = ObdParser.parseRpm(await sendReadOnlyCommand('01 0C')) ?? rpm;
      }
      if (isPidSupported(0x0D)) {
        speed = ObdParser.parseSpeed(await sendReadOnlyCommand('01 0D')) ?? speed;
      }
      if (isPidSupported(0x04)) {
        load = ObdParser.parseEngineLoad(await sendReadOnlyCommand('01 04')) ?? load;
      }
      if (isPidSupported(0x11)) {
        throttle =
            ObdParser.parseThrottle(await sendReadOnlyCommand('01 11')) ?? throttle;
      }

      // Medium PIDs rotated across cycles
      switch (_pollCycle % 4) {
        case 0:
          if (isPidSupported(0x05)) {
            coolant =
                ObdParser.parseCoolant(await sendReadOnlyCommand('01 05')) ?? coolant;
          }
          if (isPidSupported(0x0F)) {
            iat = ObdParser.parseIat(await sendReadOnlyCommand('01 0F')) ?? iat;
          }
          break;
        case 1:
          if (isPidSupported(0x10)) {
            maf = ObdParser.parseMaf(await sendReadOnlyCommand('01 10')) ?? maf;
          } else if (isPidSupported(0x0B)) {
            map = ObdParser.parseMap(await sendReadOnlyCommand('01 0B')) ?? map;
          }
          voltage =
              ObdParser.parseVoltage(await sendReadOnlyCommand('ATRV')) ?? voltage;
          break;
        case 2:
          if (isPidSupported(0x06)) {
            stft = ObdParser.parseFuelTrim(
                    await sendReadOnlyCommand('01 06'), 0x06) ??
                stft;
          }
          if (isPidSupported(0x07)) {
            ltft = ObdParser.parseFuelTrim(
                    await sendReadOnlyCommand('01 07'), 0x07) ??
                ltft;
          }
          break;
        case 3:
          if (isPidSupported(0x0E)) {
            timing = ObdParser.parseTimingAdvance(
                    await sendReadOnlyCommand('01 0E')) ??
                timing;
          }
          if (isPidSupported(0x14)) {
            o2s1 = ObdParser.parseO2Voltage(
                    await sendReadOnlyCommand('01 14'), 0x14) ??
                o2s1;
          }
          if (isPidSupported(0x15)) {
            o2s2 = ObdParser.parseO2Voltage(
                    await sendReadOnlyCommand('01 15'), 0x15) ??
                o2s2;
          }
          break;
      }

      // Slow counters every ~20 cycles
      if (_pollCycle % 20 == 0) {
        if (isPidSupported(0x1F)) {
          runTime =
              ObdParser.parseUint16(await sendReadOnlyCommand('01 1F'), 0x1F) ??
                  runTime;
        }
        if (isPidSupported(0x21)) {
          milDist =
              ObdParser.parseUint16(await sendReadOnlyCommand('01 21'), 0x21) ??
                  milDist;
        }
        if (isPidSupported(0x31)) {
          clearDist =
              ObdParser.parseUint16(await sendReadOnlyCommand('01 31'), 0x31) ??
                  clearDist;
        }
      }

      _pollCycle++;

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

    final storedRaw = await sendReadOnlyCommand('03');
    final pendingRaw = await sendReadOnlyCommand('07');
    final permanentRaw = await sendReadOnlyCommand('0A');

    final ffDtc = await sendReadOnlyCommand('02 02 00');
    final ffRpm = await sendReadOnlyCommand('02 0C 00');
    final ffSpeed = await sendReadOnlyCommand('02 0D 00');
    final ffCoolant = await sendReadOnlyCommand('02 05 00');
    final ffLoad = await sendReadOnlyCommand('02 04 00');

    final readinessRaw = await sendReadOnlyCommand('01 01');

    final vinRaw = await sendReadOnlyCommand('09 02');
    final calRaw = await sendReadOnlyCommand('09 04');
    final cvnRaw = await sendReadOnlyCommand('09 06');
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
            ? 'Auto (ATSP0)'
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

    const mids = ['06 01', '06 02', '06 21', '06 31', '06 3B', '06 A1', '06 A2', '06 A3', '06 A4', '06 A5'];
    final collected = <Mode06TestResult>[];
    for (final cmd in mids) {
      final raw = await sendReadOnlyCommand(cmd, timeout: const Duration(seconds: 2));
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

  void _handleUnexpectedDisconnect() {
    if (_userDisconnected || _disposed || _lastDevice == null) return;
    _pollTimer?.cancel();
    connectionNotifier.value = ObdConnectionStateInfo(
      mode: ObdConnectionMode.disconnected,
      deviceName: _lastDevice!.name,
      deviceAddress: _lastDevice!.address,
      statusMessage: 'Connection lost — retrying...',
    );

    if (_reconnectAttempts >= _maxReconnectAttempts) return;
    final delaySec = math.min(16, 1 << _reconnectAttempts);
    _reconnectAttempts++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: delaySec), () {
      if (_userDisconnected || _disposed || _lastDevice == null) return;
      if (_lastDevice!.isBle) {
        connectBle(_lastDevice!);
      } else {
        connectClassic(_lastDevice!);
      }
    });
  }

  Future<void> _stopAllTransports({required bool markUserDisconnected}) async {
    _userDisconnected = markUserDisconnected;
    _demoTimer?.cancel();
    _pollTimer?.cancel();
    _reconnectTimer?.cancel();
    _demoTimer = null;
    _pollTimer = null;
    _reconnectTimer = null;

    await _classicDataSub?.cancel();
    await _classicConnSub?.cancel();
    _classicDataSub = null;
    _classicConnSub = null;

    await _bleNotifySub?.cancel();
    await _bleConnSub?.cancel();
    _bleNotifySub = null;
    _bleConnSub = null;

    try {
      await _classic.disconnect();
    } catch (_) {}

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
    _telemetryController.close();
  }
}
