import 'dart:math' as math;

import '../data/civic_dtc_dictionary.dart';
import '../models/diagnostic_models.dart';
import '../models/telemetry_data.dart';

/// Pure Dart, unit-testable parser for ELM327 / OBD-II responses
/// tailored for the 2009/2010 Honda Civic 8th Gen (1.6L R16A).
class ObdParser {
  ObdParser._();

  static final RegExp _voltageRegex = RegExp(r'(\d+(?:\.\d+)?)');
  static final RegExp _hexByteRegex = RegExp(r'[0-9A-F]{2}');
  static final RegExp _isoTpLengthLineRegex = RegExp(r'^[0-9A-F]{3}$');

  /// Strips CR/LF, prompt `>`, noise text, ISO-TP length lines (`008`),
  /// and CAN frame indices (`0:`, `1:`).
  static String cleanResponse(String raw) {
    final upper = raw.toUpperCase();
    final lines = upper
        .split(RegExp(r'[\r\n>]+'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .where((l) =>
            !l.contains('SEARCHING') &&
            !l.contains('STOPPED') &&
            !l.contains('BUS INIT'))
        .where((l) => !_isoTpLengthLineRegex.hasMatch(l))
        .map((l) => l.replaceAll(RegExp(r'^[0-9A-F]+:\s*'), ''))
        .toList();
    return lines.join('');
  }

  /// Extracts raw hex byte values from an ELM327 response.
  static List<int> extractHexBytes(String raw) {
    final cleaned = cleanResponse(raw);
    if (cleaned.contains('NODATA') ||
        cleaned.contains('ERROR') ||
        cleaned.contains('UNABLETOCONNECT') ||
        cleaned.contains('CANERROR') ||
        cleaned == '?') {
      return const [];
    }
    final compact = cleaned.replaceAll(RegExp(r'[^0-9A-F]'), '');
    final bytes = <int>[];
    for (int i = 0; i + 1 < compact.length; i += 2) {
      final slice = compact.substring(i, i + 2);
      if (_hexByteRegex.hasMatch(slice)) {
        bytes.add(int.parse(slice, radix: 16));
      }
    }
    return bytes;
  }

  /// Finds the data payload bytes after `41 <PID>` (or `42 <PID> 00`).
  static List<int> extractMode01Payload(String raw, int pid) {
    final bytes = extractHexBytes(raw);
    for (int i = 0; i + 1 < bytes.length; i++) {
      if (bytes[i] == 0x41 && bytes[i + 1] == pid) {
        return bytes.sublist(i + 2);
      }
    }
    return const [];
  }

  /// Parses PID bitmask responses (`01 00` -> base 0x00, `01 20` -> base 0x20).
  static Set<int> parseSupportedPids(String raw, int basePid) {
    final payload = extractMode01Payload(raw, basePid);
    if (payload.length < 4) return {};

    final supported = <int>{};
    for (int byteIdx = 0; byteIdx < 4; byteIdx++) {
      final value = payload[byteIdx];
      for (int bit = 0; bit < 8; bit++) {
        final mask = 1 << (7 - bit);
        if ((value & mask) != 0) {
          final pid = basePid + (byteIdx * 8) + bit + 1;
          supported.add(pid);
        }
      }
    }
    return supported;
  }

  /// `01 0C`: Engine RPM -> ((A * 256) + B) / 4
  static double? parseRpm(String raw) {
    final p = extractMode01Payload(raw, 0x0C);
    if (p.length < 2) return null;
    return ((p[0] * 256) + p[1]) / 4.0;
  }

  /// `01 0D`: Vehicle Speed (km/h) -> A
  static double? parseSpeed(String raw) {
    final p = extractMode01Payload(raw, 0x0D);
    if (p.isEmpty) return null;
    return p[0].toDouble();
  }

  /// `01 05`: Coolant Temperature (°C) -> A - 40
  static double? parseCoolant(String raw) {
    final p = extractMode01Payload(raw, 0x05);
    if (p.isEmpty) return null;
    return (p[0] - 40).toDouble();
  }

  /// `01 0F`: Intake Air Temperature (°C) -> A - 40
  static double? parseIat(String raw) {
    final p = extractMode01Payload(raw, 0x0F);
    if (p.isEmpty) return null;
    return (p[0] - 40).toDouble();
  }

  /// `01 04`: Calculated Engine Load (%) -> (A * 100) / 255
  static double? parseEngineLoad(String raw) {
    final p = extractMode01Payload(raw, 0x04);
    if (p.isEmpty) return null;
    return (p[0] * 100.0) / 255.0;
  }

  /// `01 11`: Throttle Position (%) -> (A * 100) / 255
  static double? parseThrottle(String raw) {
    final p = extractMode01Payload(raw, 0x11);
    if (p.isEmpty) return null;
    return (p[0] * 100.0) / 255.0;
  }

  /// `01 10`: MAF Air Flow Rate (g/s) -> ((A * 256) + B) / 100
  static double? parseMaf(String raw) {
    final p = extractMode01Payload(raw, 0x10);
    if (p.length < 2) return null;
    return ((p[0] * 256) + p[1]) / 100.0;
  }

  /// `01 0B`: Intake Manifold Absolute Pressure (kPa) -> A
  static double? parseMap(String raw) {
    final p = extractMode01Payload(raw, 0x0B);
    if (p.isEmpty) return null;
    return p[0].toDouble();
  }

  /// `ATRV`: Battery / Alternator Voltage (V)
  static double? parseVoltage(String raw) {
    final cleaned = cleanResponse(raw);
    if (cleaned.contains('ERROR') || cleaned.contains('NODATA')) return null;
    final match = _voltageRegex.firstMatch(cleaned);
    if (match == null) return null;
    final val = double.tryParse(match.group(1)!);
    if (val == null || val < 5.0 || val > 20.0) return null;
    return val;
  }

  /// `01 06` (STFT) & `01 07` (LTFT): (A - 128) * 100 / 128
  static double? parseFuelTrim(String raw, int pid) {
    final p = extractMode01Payload(raw, pid);
    if (p.isEmpty) return null;
    return ((p[0] - 128) * 100.0) / 128.0;
  }

  /// `01 0E`: Ignition Timing Advance (°) -> (A / 2) - 64
  static double? parseTimingAdvance(String raw) {
    final p = extractMode01Payload(raw, 0x0E);
    if (p.isEmpty) return null;
    return (p[0] / 2.0) - 64.0;
  }

  /// `01 14` & `01 15`: O2 Sensor Voltage (V) -> A / 200
  static double? parseO2Voltage(String raw, int pid) {
    final p = extractMode01Payload(raw, pid);
    if (p.isEmpty) return null;
    return p[0] / 200.0;
  }

  /// `01 1F` (Run time s), `01 21` (MIL dist km), `01 31` (Dist since clear km)
  static int? parseUint16(String raw, int pid) {
    final p = extractMode01Payload(raw, pid);
    if (p.length < 2) return null;
    return (p[0] * 256) + p[1];
  }

  /// Parses CAN Multi-PID Mode `01` batch response for `010C0D11`
  /// (RPM `0C` [2B], Speed `0D` [1B], Throttle `11` [1B]) in any order.
  /// Returns `null` if no valid PID values were decoded.
  static ({double? rpm, double? speedKmh, double? throttlePct})?
      parseMultiPid010C0D11(String raw) {
    final bytes = extractHexBytes(raw);
    if (bytes.length < 3) return null;

    final startIdx = bytes.indexOf(0x41);
    if (startIdx == -1) return null;

    double? rpm;
    double? speed;
    double? throttle;

    int i = startIdx + 1;
    while (i < bytes.length) {
      final pid = bytes[i];
      if (pid == 0x0C && i + 2 < bytes.length) {
        rpm = ((bytes[i + 1] * 256) + bytes[i + 2]) / 4.0;
        i += 3;
      } else if (pid == 0x0D && i + 1 < bytes.length) {
        speed = bytes[i + 1].toDouble();
        i += 2;
      } else if (pid == 0x11 && i + 1 < bytes.length) {
        throttle = (bytes[i + 1] * 100.0) / 255.0;
        i += 2;
      } else if (pid == 0x00) {
        // Ignore ISO-TP trailing zero padding bytes
        break;
      } else {
        i++;
      }
    }

    if (rpm == null && speed == null && throttle == null) {
      return null;
    }
    return (rpm: rpm, speedKmh: speed, throttlePct: throttle);
  }

  /// Computes fuel consumption for Honda Civic R16A (1.595L gasoline).
  /// Uses MAF (`01 10`) when available, otherwise falls back to MAP Speed-Density.
  static ({double? lPer100Km, double? kmPerL, double? litersPerHour})
      calculateFuelEconomy({
    double? mafGps,
    double? mapKpa,
    double? rpm,
    double? iatC,
    required double speedKmh,
  }) {
    double? effectiveMaf = mafGps;
    if (effectiveMaf == null &&
        mapKpa != null &&
        rpm != null &&
        rpm > 0 &&
        iatC != null) {
      // Speed-density approximation for R16A 1.595L, VE = 0.85
      const double displacementL = 1.595;
      const double volumetricEfficiency = 0.85;
      const double airMolarMass = 28.97;
      const double gasConstantR = 8.314;
      final imap = (rpm * mapKpa) / (iatC + 273.15) / 2.0;
      effectiveMaf = (imap / 60.0) *
          volumetricEfficiency *
          displacementL *
          (airMolarMass / gasConstantR);
    }

    if (effectiveMaf == null || effectiveMaf <= 0) {
      return (lPer100Km: null, kmPerL: null, litersPerHour: null);
    }

    // Gasoline AFR = 14.7, density = 745 g/L
    final fuelGps = effectiveMaf / 14.7;
    final litersPerHour = (fuelGps * 3600.0) / 745.0;

    if (speedKmh < 5.0) {
      return (lPer100Km: null, kmPerL: null, litersPerHour: litersPerHour);
    }

    final lPer100 = (litersPerHour / speedKmh) * 100.0;
    final kmPerL = lPer100 > 0 ? 100.0 / lPer100 : null;
    return (
      lPer100Km: lPer100.clamp(0.1, 40.0),
      kmPerL: kmPerL?.clamp(2.5, 45.0),
      litersPerHour: litersPerHour,
    );
  }

  /// Parses DTC responses for Mode 03 (`0x43`), Mode 07 (`0x47`), Mode 0A (`0x4A`).
  static List<DtcCode> parseDtcs(String raw, DtcCategory category) {
    final bytes = extractHexBytes(raw);
    if (bytes.isEmpty) return const [];

    final header = switch (category) {
      DtcCategory.stored => 0x43,
      DtcCategory.pending => 0x47,
      DtcCategory.permanent => 0x4A,
    };

    final idx = bytes.indexOf(header);
    if (idx == -1) return const [];

    var data = bytes.sublist(idx + 1);
    if (data.isEmpty) return const [];

    // ISO 15765-4 CAN responses often include a 1-byte DTC count prefix:
    // e.g. 43 02 01 35 04 20 -> remaining length is odd (5) so first byte is count.
    if (data.length.isOdd) {
      data = data.sublist(1);
    }

    final found = <String>{};
    final result = <DtcCode>[];
    for (int i = 0; i + 1 < data.length; i += 2) {
      final b1 = data[i];
      final b2 = data[i + 1];
      if (b1 == 0 && b2 == 0) continue;

      final code = _decodeDtcPair(b1, b2);
      if (found.add(code)) {
        result.add(CivicDtcDictionary.lookup(code, category));
      }
    }
    return result;
  }

  static String _decodeDtcPair(int b1, int b2) {
    const prefixes = ['P', 'C', 'B', 'U'];
    final prefix = prefixes[(b1 >> 6) & 0x03];
    final d1 = ((b1 >> 4) & 0x03).toString();
    final d2 = (b1 & 0x0F).toRadixString(16).toUpperCase();
    final d3 = ((b2 >> 4) & 0x0F).toRadixString(16).toUpperCase();
    final d4 = (b2 & 0x0F).toRadixString(16).toUpperCase();
    return '$prefix$d1$d2$d3$d4';
  }

  /// Extracts Mode 02 Freeze Frame payload after `42 <PID> <FRAME>`.
  static List<int> extractMode02Payload(String raw, int pid) {
    final bytes = extractHexBytes(raw);
    for (int i = 0; i + 2 < bytes.length; i++) {
      if (bytes[i] == 0x42 && bytes[i + 1] == pid) {
        return bytes.sublist(i + 3);
      }
    }
    return const [];
  }

  static FreezeFrameData? parseFreezeFrame({
    String? dtcRaw,
    String? rpmRaw,
    String? speedRaw,
    String? coolantRaw,
    String? loadRaw,
  }) {
    String? dtcCode;
    if (dtcRaw != null) {
      final p = extractMode02Payload(dtcRaw, 0x02);
      if (p.length >= 2 && (p[0] != 0 || p[1] != 0)) {
        dtcCode = _decodeDtcPair(p[0], p[1]);
      }
    }

    double? rpm;
    if (rpmRaw != null) {
      final p = extractMode02Payload(rpmRaw, 0x0C);
      if (p.length >= 2) rpm = ((p[0] * 256) + p[1]) / 4.0;
    }

    double? speed;
    if (speedRaw != null) {
      final p = extractMode02Payload(speedRaw, 0x0D);
      if (p.isNotEmpty) speed = p[0].toDouble();
    }

    double? coolant;
    if (coolantRaw != null) {
      final p = extractMode02Payload(coolantRaw, 0x05);
      if (p.isNotEmpty) coolant = (p[0] - 40).toDouble();
    }

    double? load;
    if (loadRaw != null) {
      final p = extractMode02Payload(loadRaw, 0x04);
      if (p.isNotEmpty) load = (p[0] * 100.0) / 255.0;
    }

    final frame = FreezeFrameData(
      dtcCode: dtcCode,
      rpm: rpm,
      speedKmh: speed,
      coolantC: coolant,
      engineLoadPct: load,
      capturedAt: DateTime.now(),
    );
    return frame.hasData ? frame : null;
  }

  /// Parses `01 01` I/M Readiness Monitors (`41 01 A B C D`).
  static List<ReadinessMonitor> parseReadinessMonitors(String raw) {
    final p = extractMode01Payload(raw, 0x01);
    if (p.length < 4) return const [];

    final b = p[1];
    final c = p[2];
    final d = p[3];

    ReadinessState eval(int availByte, int incByte, int bit) {
      final mask = 1 << bit;
      if ((availByte & mask) == 0) return ReadinessState.notApplicable;
      return (incByte & mask) == 0
          ? ReadinessState.ready
          : ReadinessState.notReady;
    }

    return [
      ReadinessMonitor(
        nameEn: 'Misfire',
        nameAr: 'التقطيع (Misfire)',
        state: eval(b, b >> 4, 0),
      ),
      ReadinessMonitor(
        nameEn: 'Fuel System',
        nameAr: 'نظام الوقود',
        state: eval(b, b >> 4, 1),
      ),
      ReadinessMonitor(
        nameEn: 'Components',
        nameAr: 'الحساسات الأساسية',
        state: eval(b, b >> 4, 2),
      ),
      ReadinessMonitor(
        nameEn: 'Catalyst',
        nameAr: 'علبة البيئة',
        state: eval(c, d, 0),
      ),
      ReadinessMonitor(
        nameEn: 'EVAP System',
        nameAr: 'نظام بخار الوقود',
        state: eval(c, d, 2),
      ),
      ReadinessMonitor(
        nameEn: 'O2 Sensor',
        nameAr: 'حساسات الشكمان',
        state: eval(c, d, 5),
      ),
      ReadinessMonitor(
        nameEn: 'O2 Heater',
        nameAr: 'سخان الشكمان',
        state: eval(c, d, 6),
      ),
      ReadinessMonitor(
        nameEn: 'EGR / VVT',
        nameAr: 'نظام EGR / VTEC',
        state: eval(c, d, 7),
      ),
    ];
  }

  /// Parses ISO 15765-4 CAN Mode `$06` records:
  /// `46 <MID> <TID> <UASID> <VAL_H> <VAL_L> <MIN_H> <MIN_L> <MAX_H> <MAX_L>`
  static List<Mode06TestResult> parseMode06Results(String raw) {
    final bytes = extractHexBytes(raw);
    if (bytes.length < 10) return const [];

    final results = <Mode06TestResult>[];
    int i = 0;
    while (i + 9 < bytes.length) {
      if (bytes[i] != 0x46) {
        i++;
        continue;
      }

      // Consume consecutive 9-byte Mode 06 records inside one 0x46 response
      int cursor = i + 1;
      while (cursor + 8 < bytes.length) {
        // Stop if a new frame header 0x46 starts right after record boundary
        if (bytes[cursor] == 0x46 && cursor > i + 1) break;

        final mid = bytes[cursor];
        final tid = bytes[cursor + 1];
        final uasid = bytes[cursor + 2];
        final rawVal = (bytes[cursor + 3] << 8) | bytes[cursor + 4];
        final rawMin = (bytes[cursor + 5] << 8) | bytes[cursor + 6];
        final rawMax = (bytes[cursor + 7] << 8) | bytes[cursor + 8];

        final scale = _uasidScale(uasid);
        final val = scale.signed
            ? _toSigned16(rawVal) * scale.factor
            : rawVal * scale.factor;
        final minV = scale.signed
            ? _toSigned16(rawMin) * scale.factor
            : rawMin * scale.factor;
        final maxV = scale.signed
            ? _toSigned16(rawMax) * scale.factor
            : rawMax * scale.factor;

        final meta = _mode06Meta(mid, tid);
        final passed = val >= minV && val <= maxV;
        final hexSlice = bytes
            .sublist(cursor, cursor + 9)
            .map((e) => e.toRadixString(16).toUpperCase().padLeft(2, '0'))
            .join(' ');

        results.add(
          Mode06TestResult(
            mid: mid,
            tid: tid,
            uasid: uasid,
            componentEn: meta.en,
            componentAr: meta.ar,
            testNameEn: meta.test,
            value: val,
            minLimit: minV,
            maxLimit: maxV,
            unit: scale.unit,
            passed: passed,
            rawHex: hexSlice,
          ),
        );
        cursor += 9;
      }
      i = cursor;
    }

    return results;
  }

  static int _toSigned16(int raw) => raw >= 0x8000 ? raw - 0x10000 : raw;

  static ({double factor, String unit, bool signed}) _uasidScale(int uasid) {
    switch (uasid) {
      case 0x01:
        return (factor: 1.0, unit: 'cnt', signed: false);
      case 0x02:
        return (factor: 0.1, unit: 'cnt', signed: false);
      case 0x04:
        return (factor: 0.001, unit: 'V', signed: false);
      case 0x06:
        return (factor: 0.01, unit: 'mV', signed: false);
      case 0x0A:
        return (factor: 0.122, unit: 'mV', signed: false);
      case 0x0B:
        return (factor: 0.001, unit: '', signed: false);
      case 0x0C:
        return (factor: 0.01, unit: 'ms', signed: false);
      case 0x10:
        return (factor: 1.0, unit: 'ms', signed: false);
      case 0x11:
        return (factor: 100.0, unit: 'ms', signed: false);
      case 0x24:
        return (factor: 1.0, unit: 'cnt', signed: false);
      case 0x30:
        return (factor: 0.001526, unit: '%', signed: false);
      case 0x81:
        return (factor: 1.0, unit: 'cnt', signed: true);
      case 0x83:
        return (factor: 0.01, unit: 'V', signed: true);
      case 0x84:
        return (factor: 0.001, unit: 'V', signed: true);
      case 0xFD:
        return (factor: 0.01, unit: 'Pa', signed: true);
      default:
        return (factor: 1.0, unit: 'raw', signed: false);
    }
  }

  static ({String en, String ar, String test}) _mode06Meta(int mid, int tid) {
    final tidStr = 'TID 0x${tid.toRadixString(16).toUpperCase().padLeft(2, '0')}';
    if (mid == 0x21) {
      return (
        en: 'Catalyst Monitor Bank 1',
        ar: 'فحص كفاءة علبة البيئة',
        test: 'Switching Ratio ($tidStr)',
      );
    }
    if (mid == 0x01 || mid == 0x02) {
      final sensorNum = mid == 0x01 ? 1 : 2;
      return (
        en: 'O2 Sensor Bank 1 S$sensorNum',
        ar: sensorNum == 1 ? 'حساس الشكمان الأمامي' : 'حساس الشكمان الخلفي',
        test: 'Voltage / Response ($tidStr)',
      );
    }
    if (mid == 0x31) {
      return (
        en: 'EGR Monitor Bank 1',
        ar: 'فحص صمام EGR',
        test: 'Flow Check ($tidStr)',
      );
    }
    if (mid == 0x3A || mid == 0x3B) {
      return (
        en: 'EVAP Leak Monitor',
        ar: 'فحص تسريب بخار الوقود',
        test: 'Pressure Decay ($tidStr)',
      );
    }
    if (mid == 0xA1) {
      return (
        en: 'Misfire General',
        ar: 'التقطيع العام',
        test: 'EWMA / Total ($tidStr)',
      );
    }
    if (mid >= 0xA2 && mid <= 0xA5) {
      final cyl = mid - 0xA1;
      return (
        en: 'Misfire Cylinder $cyl',
        ar: 'تقطيع السلندر رقم $cyl',
        test: 'Cylinder Count ($tidStr)',
      );
    }
    return (
      en: 'Monitor 0x${mid.toRadixString(16).toUpperCase().padLeft(2, '0')}',
      ar: 'مراقب تشخيص ذاتي',
      test: tidStr,
    );
  }

  /// Parses `09 02` ASCII VIN response (`49 02 01 ...`).
  static String parseVehicleInfoVin(String raw) {
    final bytes = extractHexBytes(raw);
    final idx = _findPair(bytes, 0x49, 0x02);
    if (idx == -1) return 'N/A';

    final ascii = StringBuffer();
    for (int i = idx + 2; i < bytes.length; i++) {
      final b = bytes[i];
      // Skip frame count prefix bytes (0x01) and non-printable chars
      if (b >= 0x30 && b <= 0x5A && (b <= 0x39 || b >= 0x41)) {
        ascii.writeCharCode(b);
      }
    }
    final vin = ascii.toString();
    return vin.length >= 11 ? vin.substring(0, math.min(vin.length, 17)) : 'N/A';
  }

  /// Parses `09 04` Calibration ID (`49 04 01 ...`).
  static String parseCalibrationId(String raw) {
    final bytes = extractHexBytes(raw);
    final idx = _findPair(bytes, 0x49, 0x04);
    if (idx == -1) return 'N/A';

    final ascii = StringBuffer();
    for (int i = idx + 3; i < bytes.length; i++) {
      final b = bytes[i];
      if (b >= 0x20 && b <= 0x7E) {
        ascii.writeCharCode(b);
      }
    }
    final text = ascii.toString().trim();
    return text.isEmpty ? 'N/A' : text;
  }

  /// Parses `09 06` Calibration Verification Number (CVN).
  static String parseCvn(String raw) {
    final bytes = extractHexBytes(raw);
    final idx = _findPair(bytes, 0x49, 0x06);
    if (idx == -1) return 'N/A';

    final start = (bytes.length - (idx + 2) >= 5) ? idx + 3 : idx + 2;
    final slice = bytes.sublist(start, math.min(start + 4, bytes.length));
    if (slice.isEmpty) return 'N/A';
    return slice
        .map((b) => b.toRadixString(16).toUpperCase().padLeft(2, '0'))
        .join('');
  }

  static int _findPair(List<int> bytes, int a, int b) {
    for (int i = 0; i + 1 < bytes.length; i++) {
      if (bytes[i] == a && bytes[i + 1] == b) return i;
    }
    return -1;
  }

  /// Evaluates battery cranking voltage drop and alternator charging stability.
  static BatteryAlternatorStatus evaluateBatteryAlternator({
    required double? currentVoltage,
    required double? minCrankingVoltage,
    required double? avgRunningVoltage,
    required double? rpm,
  }) {
    final running = (rpm ?? 0) > 450;
    final v = avgRunningVoltage ?? currentVoltage;

    if (v == null) {
      return const BatteryAlternatorStatus(
        verdictEn: 'Awaiting Voltage Data',
        verdictAr: 'في انتظار قراءة الجهد من المحول',
        severity: HealthSeverity.warning,
      );
    }

    if (running) {
      if (v < 12.2) {
        return BatteryAlternatorStatus(
          currentVoltage: currentVoltage,
          minCrankingVoltage: minCrankingVoltage,
          avgRunningVoltage: avgRunningVoltage,
          verdictEn: 'Alternator Undercharging (<12.2V)',
          verdictAr: 'ضعف واضح في شحن الدينامو! افحص الدينامو والسير فوراً.',
          severity: HealthSeverity.critical,
        );
      }
      if (v < 13.4 || v > 14.8) {
        return BatteryAlternatorStatus(
          currentVoltage: currentVoltage,
          minCrankingVoltage: minCrankingVoltage,
          avgRunningVoltage: avgRunningVoltage,
          verdictEn: v > 14.8
              ? 'Overcharging Risk (>14.8V)'
              : 'Marginal Charging (12.2–13.4V)',
          verdictAr: v > 14.8
              ? 'شحن زائد من كتاوت الدينامو — قد يضر البطارية.'
              : 'شحن الدينامو أقل من المثالي (13.6–14.4V) — راقب القراءة.',
          severity: HealthSeverity.warning,
        );
      }
    }

    if (minCrankingVoltage != null && minCrankingVoltage < 9.6) {
      return BatteryAlternatorStatus(
        currentVoltage: currentVoltage,
        minCrankingVoltage: minCrankingVoltage,
        avgRunningVoltage: avgRunningVoltage,
        verdictEn: 'Weak Battery on Crank (<9.6V)',
        verdictAr: 'هبوط شديد أثناء التشغيل — البطارية ضعيفة وقد تحتاج تغيير قريباً.',
        severity: HealthSeverity.warning,
      );
    }

    return BatteryAlternatorStatus(
      currentVoltage: currentVoltage,
      minCrankingVoltage: minCrankingVoltage,
      avgRunningVoltage: avgRunningVoltage,
      verdictEn: 'Battery & Alternator Healthy',
      verdictAr: 'البطارية والدينامو في حالة ممتازة (13.6–14.4V).',
      severity: HealthSeverity.healthy,
    );
  }

  /// Calculates Civic R16A Health Score (0–100%) with Arabic recommendations.
  static EngineHealthReport evaluateEngineHealth({
    required TelemetrySnapshot snapshot,
    required int activeDtcCount,
    double? o2S1Range,
  }) {
    final recs = <String>[];

    // Coolant stability (max 25 pts)
    int coolantScore = 22;
    final coolant = snapshot.coolantC;
    if (coolant != null) {
      if (coolant >= 85 && coolant <= 95) {
        coolantScore = 25;
      } else if (coolant >= 75 && coolant <= 98) {
        coolantScore = 18;
        if (coolant > 95) {
          recs.add('الحرارة تميل للارتفاع (${coolant.toStringAsFixed(0)}°C) — افحص مروحة التبريد وسقف الردياتير.');
        }
      } else if (coolant > 98) {
        coolantScore = 5;
        recs.add('تحذير: حرارة المحرك مرتفعة جداً (${coolant.toStringAsFixed(0)}°C)! توقف وأطفئ التكييف فوراً.');
      } else {
        coolantScore = 14;
        recs.add('المحرك لم يصل لحرارة التشغيل المثالية بعد (أقل من 85°C) أو الثرموستات مفتوح.');
      }
    }

    // Alternator output (max 20 pts)
    int altScore = 18;
    final volt = snapshot.voltageV;
    if (volt != null) {
      if (volt >= 13.6 && volt <= 14.4) {
        altScore = 20;
      } else if (volt >= 13.0 && volt <= 14.7) {
        altScore = 15;
        recs.add('جهد الشحن خارج النطاق المثالي قليلاً (${volt.toStringAsFixed(1)}V).');
      } else if (volt < 12.2) {
        altScore = 4;
        recs.add('خطر: جهد الدينامو منخفض (${volt.toStringAsFixed(1)}V) — افحص الشحن والبطارية.');
      } else {
        altScore = 12;
      }
    }

    // LTFT stability (max 25 pts)
    int trimScore = 22;
    final ltft = snapshot.ltftPct;
    if (ltft != null) {
      final absLtft = ltft.abs();
      if (absLtft <= 7.0) {
        trimScore = 25;
      } else if (absLtft <= 12.0) {
        trimScore = 16;
        recs.add('تعديل الوقود LTFT عند ${ltft.toStringAsFixed(1)}% — راقب الفلتر وبوابة الهواء.');
      } else {
        trimScore = 6;
        recs.add('خلل في خليط الوقود (LTFT ${ltft.toStringAsFixed(1)}%) — افحص تسريب الهواء أو الرشاشات.');
      }
    }

    // O2 Switching (max 15 pts)
    int o2Score = 13;
    final s1 = snapshot.o2B1S1V;
    final s2 = snapshot.o2B1S2V;
    if (o2S1Range != null && o2S1Range >= 0.45) {
      o2Score = 15;
    } else if (s1 != null && s1 >= 0.1 && s1 <= 0.9) {
      o2Score = 13;
    } else if (s1 != null) {
      o2Score = 7;
      recs.add('قراءة حساس الشكمان الأمامي غير منتظمة — افحص الحساس أو العادم.');
    }
    if (s2 != null && (s2 < 0.45 || s2 > 0.88)) {
      o2Score = math.max(5, o2Score - 4);
      recs.add('حساس الشكمان الخلفي خارج النطاق المستقر (0.60–0.78V) — راقب كفاءة الكتالايزر.');
    }

    // Active DTC penalty (max 15 pts)
    final dtcScore = math.max(0, 15 - (activeDtcCount * 7));
    if (activeDtcCount > 0) {
      recs.add('يوجد $activeDtcCount كود عطل مسجل — راجع تبويب Diagnostics للتفاصيل.');
    }

    final total = (coolantScore + altScore + trimScore + o2Score + dtcScore)
        .clamp(0, 100);

    if (recs.isEmpty) {
      recs.add('محرك Civic R16A يعمل بكفاءة ممتازة وجميع القراءات ضمن النطاق المثالي.');
    }

    final (labelEn, labelAr, severity) = total >= 85
        ? ('OPTIMAL', 'حالة ممتازة', HealthSeverity.healthy)
        : total >= 65
            ? ('FAIR — MONITOR', 'حالة جيدة مع ملاحظات', HealthSeverity.warning)
            : ('NEEDS ATTENTION', 'يحتاج فحص قريب', HealthSeverity.critical);

    return EngineHealthReport(
      score: total,
      coolantScore: coolantScore,
      alternatorScore: altScore,
      fuelTrimScore: trimScore,
      o2Score: o2Score,
      dtcScore: dtcScore,
      statusLabelEn: labelEn,
      statusLabelAr: labelAr,
      severity: severity,
      recommendationsAr: recs,
    );
  }
}
