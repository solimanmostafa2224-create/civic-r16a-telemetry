import 'dart:math' as math;

import '../data/civic_dtc_dictionary.dart';
import '../models/diagnostic_models.dart';
import '../models/telemetry_data.dart';
import 'obd_parser.dart';

/// Generates realistic 2009/2010 Honda Civic 1.6L R16A telemetry for Demo Mode
/// (100% offline testing without a vehicle adapter).
class ObdDemoSimulator {
  double _tick = 0;
  int _runTimeSec = 420;
  bool _sprintActive = false;
  double _sprintTimeSec = 0;

  /// Triggers a realistic 0–100 km/h sprint (~9.4s) to test the Performance Timer.
  void triggerZeroToHundredSprint() {
    _sprintActive = true;
    _sprintTimeSec = 0;
  }

  void cancelSprint() {
    _sprintActive = false;
    _sprintTimeSec = 0;
  }

  TelemetrySnapshot nextSnapshot(Duration dt) {
    final dtSec = dt.inMilliseconds / 1000.0;
    _tick += dtSec;
    _runTimeSec = 420 + _tick.floor();

    double speed;
    double rpm;
    double throttle;
    double load;

    if (_sprintActive) {
      _sprintTimeSec += dtSec;
      if (_sprintTimeSec < 0.8) {
        // Hold briefly at 0 km/h so timer arms cleanly
        speed = 0;
        rpm = 950 + 250 * math.sin(_sprintTimeSec * 8);
        throttle = 13;
        load = 22;
      } else {
        final t = _sprintTimeSec - 0.8;
        // Realistic R16A automatic/manual acceleration curve to ~110 km/h in ~10s
        speed = (t * 11.4).clamp(0, 118);
        final gearPhase = (speed % 36) / 36.0;
        rpm = (2400 + gearPhase * 4550).clamp(2400, 7100);
        throttle = 84 + 6 * math.sin(t * 2);
        load = 88 + 5 * math.cos(t * 1.5);
        if (speed >= 112) {
          _sprintActive = false;
        }
      }
    } else {
      // Smooth driving wave: idle -> city acceleration -> highway cruise -> decel
      final cycle = (_tick % 32.0);
      if (cycle < 5.0) {
        speed = 0;
        rpm = 760 + 28 * math.sin(_tick * 3.1);
        throttle = 13.2 + 0.5 * math.sin(_tick * 2.0);
        load = 22.0 + 1.8 * math.sin(_tick * 1.5);
      } else if (cycle < 15.0) {
        final p = (cycle - 5.0) / 10.0;
        speed = p * 88.0;
        rpm = 1600 + (p * 3200) + 400 * math.sin(p * math.pi * 3);
        throttle = 32 + 24 * math.sin(p * math.pi);
        load = 42 + 30 * math.sin(p * math.pi);
      } else if (cycle < 25.0) {
        final p = (cycle - 15.0) / 10.0;
        speed = 88.0 + 12.0 * math.sin(p * math.pi * 2);
        rpm = 2650 + 380 * math.sin(p * math.pi * 2);
        throttle = 26 + 6 * math.sin(p * math.pi * 2);
        load = 38 + 8 * math.sin(p * math.pi * 2);
      } else {
        final p = (cycle - 25.0) / 7.0;
        speed = (1.0 - p) * 88.0;
        rpm = 820 + (1.0 - p) * 2000;
        throttle = 13.5 + (1.0 - p) * 8;
        load = 20 + (1.0 - p) * 14;
      }
    }

    final coolant = 89.5 + 3.2 * math.sin(_tick * 0.14); // 86.3–92.7°C
    final iat = 36.0 + 3.5 * math.sin(_tick * 0.08);
    final stft = 1.4 * math.sin(_tick * 0.9) + 0.8 * math.cos(_tick * 0.35);
    final ltft = 1.6 + 0.7 * math.sin(_tick * 0.06);
    final timing = 12.0 + (rpm / 7000.0) * 22.0 + 1.5 * math.sin(_tick * 0.7);
    final o2s1 = 0.48 + 0.34 * math.sin(_tick * 2.6);
    final o2s2 = 0.69 + 0.03 * math.sin(_tick * 0.4);
    final voltage = 14.08 + 0.12 * math.sin(_tick * 0.5);
    final maf = (rpm / 800.0) * (1.85 + throttle / 16.0);
    final map = 31.0 + (throttle / 100.0) * 66.0;

    final econ = ObdParser.calculateFuelEconomy(
      mafGps: maf,
      mapKpa: map,
      rpm: rpm,
      iatC: iat,
      speedKmh: speed,
    );

    return TelemetrySnapshot(
      timestamp: DateTime.now(),
      rpm: rpm,
      speedKmh: speed,
      coolantC: coolant,
      iatC: iat,
      engineLoadPct: load.clamp(12, 99),
      throttlePct: throttle.clamp(11, 96),
      mafGps: maf,
      mapKpa: map,
      fuelLPer100Km: econ.lPer100Km,
      fuelKmPerL: econ.kmPerL,
      litersPerHour: econ.litersPerHour,
      voltageV: voltage,
      stftPct: stft,
      ltftPct: ltft,
      timingAdvanceDeg: timing,
      o2B1S1V: o2s1.clamp(0.08, 0.90),
      o2B1S2V: o2s2,
      runTimeSec: _runTimeSec,
      milDistanceKm: 0,
      sinceClearDistanceKm: 4820,
    );
  }

  List<Mode06TestResult> demoMode06Results() => const [
        Mode06TestResult(
          mid: 0x21,
          tid: 0x80,
          uasid: 0x0B,
          componentEn: 'Catalyst Monitor Bank 1',
          componentAr: 'فحص كفاءة علبة البيئة',
          testNameEn: 'OSC Ratio',
          value: 0.24,
          minLimit: 0.00,
          maxLimit: 0.65,
          unit: '',
          passed: true,
          rawHex: '21 80 0B 00 F0 00 00 02 8A',
        ),
        Mode06TestResult(
          mid: 0x01,
          tid: 0x01,
          uasid: 0x04,
          componentEn: 'O2 Sensor Bank 1 S1',
          componentAr: 'حساس الشكمان الأمامي',
          testNameEn: 'Rich-to-Lean Switch',
          value: 0.45,
          minLimit: 0.30,
          maxLimit: 0.65,
          unit: 'V',
          passed: true,
          rawHex: '01 01 04 01 C2 01 2C 02 8A',
        ),
        Mode06TestResult(
          mid: 0x02,
          tid: 0x01,
          uasid: 0x04,
          componentEn: 'O2 Sensor Bank 1 S2',
          componentAr: 'حساس الشكمان الخلفي',
          testNameEn: 'Steady State Bias',
          value: 0.69,
          minLimit: 0.55,
          maxLimit: 0.85,
          unit: 'V',
          passed: true,
          rawHex: '02 01 04 02 B2 02 26 03 52',
        ),
        Mode06TestResult(
          mid: 0x31,
          tid: 0x81,
          uasid: 0x30,
          componentEn: 'EGR Monitor Bank 1',
          componentAr: 'فحص صمام EGR',
          testNameEn: 'Flow Differential',
          value: 14.2,
          minLimit: 5.0,
          maxLimit: 40.0,
          unit: '%',
          passed: true,
          rawHex: '31 81 30 24 58 0C CC 66 66',
        ),
        Mode06TestResult(
          mid: 0x3B,
          tid: 0x80,
          uasid: 0xFD,
          componentEn: 'EVAP Leak Monitor',
          componentAr: 'فحص تسريب بخار الوقود',
          testNameEn: '0.020" Decay Check',
          value: 2.1,
          minLimit: 0.0,
          maxLimit: 12.0,
          unit: 'Pa',
          passed: true,
          rawHex: '3B 80 FD 00 D2 00 00 04 B0',
        ),
        Mode06TestResult(
          mid: 0xA2,
          tid: 0x0B,
          uasid: 0x01,
          componentEn: 'Misfire Cylinder 1',
          componentAr: 'تقطيع السلندر رقم 1',
          testNameEn: '1000-Rev Count',
          value: 0,
          minLimit: 0,
          maxLimit: 10,
          unit: 'cnt',
          passed: true,
          rawHex: 'A2 0B 01 00 00 00 00 00 0A',
        ),
        Mode06TestResult(
          mid: 0xA3,
          tid: 0x0B,
          uasid: 0x01,
          componentEn: 'Misfire Cylinder 2',
          componentAr: 'تقطيع السلندر رقم 2',
          testNameEn: '1000-Rev Count',
          value: 0,
          minLimit: 0,
          maxLimit: 10,
          unit: 'cnt',
          passed: true,
          rawHex: 'A3 0B 01 00 00 00 00 00 0A',
        ),
        Mode06TestResult(
          mid: 0xA4,
          tid: 0x0B,
          uasid: 0x01,
          componentEn: 'Misfire Cylinder 3',
          componentAr: 'تقطيع السلندر رقم 3',
          testNameEn: '1000-Rev Count',
          value: 1,
          minLimit: 0,
          maxLimit: 10,
          unit: 'cnt',
          passed: true,
          rawHex: 'A4 0B 01 00 01 00 00 00 0A',
        ),
        Mode06TestResult(
          mid: 0xA5,
          tid: 0x0B,
          uasid: 0x01,
          componentEn: 'Misfire Cylinder 4',
          componentAr: 'تقطيع السلندر رقم 4',
          testNameEn: '1000-Rev Count',
          value: 0,
          minLimit: 0,
          maxLimit: 10,
          unit: 'cnt',
          passed: true,
          rawHex: 'A5 0B 01 00 00 00 00 00 0A',
        ),
      ];

  DiagnosticScanResult demoDiagnosticScan() {
    return DiagnosticScanResult(
      storedDtcs: const [],
      pendingDtcs: [
        CivicDtcDictionary.lookup('P0420', DtcCategory.pending),
      ],
      permanentDtcs: const [],
      freezeFrame: FreezeFrameData(
        dtcCode: 'P0420',
        rpm: 2450,
        speedKmh: 76,
        coolantC: 91,
        engineLoadPct: 44,
        capturedAt: DateTime.now().subtract(const Duration(days: 2)),
      ),
      readinessMonitors: const [
        ReadinessMonitor(
          nameEn: 'Misfire',
          nameAr: 'التقطيع (Misfire)',
          state: ReadinessState.ready,
        ),
        ReadinessMonitor(
          nameEn: 'Fuel System',
          nameAr: 'نظام الوقود',
          state: ReadinessState.ready,
        ),
        ReadinessMonitor(
          nameEn: 'Components',
          nameAr: 'الحساسات الأساسية',
          state: ReadinessState.ready,
        ),
        ReadinessMonitor(
          nameEn: 'Catalyst',
          nameAr: 'علبة البيئة',
          state: ReadinessState.ready,
        ),
        ReadinessMonitor(
          nameEn: 'EVAP System',
          nameAr: 'نظام بخار الوقود',
          state: ReadinessState.ready,
        ),
        ReadinessMonitor(
          nameEn: 'O2 Sensor',
          nameAr: 'حساسات الشكمان',
          state: ReadinessState.ready,
        ),
        ReadinessMonitor(
          nameEn: 'O2 Heater',
          nameAr: 'سخان الشكمان',
          state: ReadinessState.ready,
        ),
        ReadinessMonitor(
          nameEn: 'EGR / VVT',
          nameAr: 'نظام EGR / VTEC',
          state: ReadinessState.ready,
        ),
      ],
      vehicleInfo: const VehicleInfo(
        vin: 'JHMFD16509S200816',
        calibrationId: '37805-RNA-E540',
        cvn: 'A4B29C1F',
        protocol: 'ISO 15765-4 (CAN 11/500)',
      ),
      scannedAt: DateTime.now(),
    );
  }
}
