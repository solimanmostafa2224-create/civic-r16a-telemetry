import 'package:civic_r16a_telemetry/models/diagnostic_models.dart';
import 'package:civic_r16a_telemetry/services/obd_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ObdParser PID formulas', () {
    test('parses supported PID bitmasks (01 00 & 01 20)', () {
      // Bitmask 0xBE1FA813 -> classic Civic CAN set including 0x01,03,04,05,06,07,0C,0D,0E,0F,10,11,14,15,1F,20
      final pids = ObdParser.parseSupportedPids('41 00 BE 1F A8 13\r>', 0x00);
      expect(pids.contains(0x04), isTrue);
      expect(pids.contains(0x05), isTrue);
      expect(pids.contains(0x0C), isTrue);
      expect(pids.contains(0x0D), isTrue);
      expect(pids.contains(0x11), isTrue);
      expect(pids.contains(0x20), isTrue);
      expect(pids.contains(0x02), isFalse);

      final pids20 = ObdParser.parseSupportedPids('41 20 80 02 00 00\r>', 0x20);
      expect(pids20.contains(0x21), isTrue);
      expect(pids20.contains(0x2F), isTrue);
    });

    test('decodes core Civic R16A live PIDs accurately', () {
      expect(ObdParser.parseRpm('41 0C 0B B8\r>'), closeTo(750.0, 0.01));
      expect(ObdParser.parseRpm('41 0C 6A 40\r>'), closeTo(6800.0, 0.01));
      expect(ObdParser.parseSpeed('41 0D 64\r>'), closeTo(100.0, 0.01));
      expect(ObdParser.parseCoolant('41 05 82\r>'), closeTo(90.0, 0.01));
      expect(ObdParser.parseIat('41 0F 46\r>'), closeTo(30.0, 0.01));
      expect(ObdParser.parseEngineLoad('41 04 80\r>'), closeTo(50.19, 0.1));
      expect(ObdParser.parseThrottle('41 11 FF\r>'), closeTo(100.0, 0.01));
      expect(ObdParser.parseMaf('41 10 02 58\r>'), closeTo(6.0, 0.01));
      expect(ObdParser.parseMap('41 0B 64\r>'), closeTo(100.0, 0.01));
      expect(ObdParser.parseVoltage('14.1V\r>'), closeTo(14.1, 0.01));
      expect(ObdParser.parseFuelTrim('41 06 80\r>', 0x06), closeTo(0.0, 0.01));
      expect(ObdParser.parseFuelTrim('41 07 90\r>', 0x07), closeTo(12.5, 0.01));
      expect(ObdParser.parseTimingAdvance('41 0E A0\r>'), closeTo(16.0, 0.01));
      expect(ObdParser.parseO2Voltage('41 14 8C\r>', 0x14), closeTo(0.70, 0.01));
      expect(ObdParser.parseO2Voltage('41 15 46\r>', 0x15), closeTo(0.35, 0.01));
      expect(ObdParser.parseUint16('41 1F 01 2C\r>', 0x1F), equals(300));
      expect(ObdParser.parseUint16('41 21 00 10\r>', 0x21), equals(16));
      expect(ObdParser.parseUint16('41 31 12 D4\r>', 0x31), equals(4820));
    });

    test('computes fuel economy via MAF and MAP speed-density fallback', () {
      final mafEcon = ObdParser.calculateFuelEconomy(
        mafGps: 8.5,
        speedKmh: 90,
      );
      expect(mafEcon.lPer100Km, isNotNull);
      expect(mafEcon.kmPerL, isNotNull);
      expect(mafEcon.lPer100Km!, closeTo(3.11, 0.2));

      final mapEcon = ObdParser.calculateFuelEconomy(
        mapKpa: 45,
        rpm: 2400,
        iatC: 35,
        speedKmh: 80,
      );
      expect(mapEcon.lPer100Km, isNotNull);
      expect(mapEcon.kmPerL, greaterThan(5.0));

      final idleEcon = ObdParser.calculateFuelEconomy(
        mafGps: 2.1,
        speedKmh: 0,
      );
      expect(idleEcon.lPer100Km, isNull);
      expect(idleEcon.litersPerHour, isNotNull);
    });

    test('decodes Mode 03 / 07 / 0A DTCs and ignores 0000 padding', () {
      final stored = ObdParser.parseDtcs(
        '43 02 01 35 04 20 00 00\r>',
        DtcCategory.stored,
      );
      expect(stored.map((d) => d.code).toList(), equals(['P0135', 'P0420']));
      expect(stored.first.titleAr, contains('حساس الشكمان'));

      final pending = ObdParser.parseDtcs(
        '47 01 01 71 00 00\r>',
        DtcCategory.pending,
      );
      expect(pending.map((d) => d.code).toList(), equals(['P0171']));

      final permanent = ObdParser.parseDtcs(
        '4A 03 00\r>',
        DtcCategory.permanent,
      );
      expect(permanent.map((d) => d.code).toList(), equals(['P0300']));
    });

    test('decodes Mode 02 Freeze Frame and 01 01 Readiness Monitors', () {
      final ff = ObdParser.parseFreezeFrame(
        dtcRaw: '42 02 00 04 20',
        rpmRaw: '42 0C 00 23 28',
        speedRaw: '42 0D 00 4C',
        coolantRaw: '42 05 00 83',
        loadRaw: '42 04 00 73',
      );
      expect(ff, isNotNull);
      expect(ff!.dtcCode, equals('P0420'));
      expect(ff.rpm, closeTo(2250, 0.5));
      expect(ff.speedKmh, closeTo(76, 0.5));
      expect(ff.coolantC, closeTo(91, 0.5));
      expect(ff.engineLoadPct, closeTo(45.1, 0.5));

      final monitors = ObdParser.parseReadinessMonitors('41 01 00 07 65 00');
      expect(monitors.length, equals(8));
      expect(
        monitors.firstWhere((m) => m.nameEn == 'Misfire').state,
        equals(ReadinessState.ready),
      );
      expect(
        monitors.firstWhere((m) => m.nameEn == 'Catalyst').state,
        equals(ReadinessState.ready),
      );
    });

    test('decodes Mode 06 CAN records accurately', () {
      // MID 0xA2 (Cyl 1 Misfire), TID 0x0B, UASID 0x01 (cnt), val=2, min=0, max=10
      final res = ObdParser.parseMode06Results(
        '46 A2 0B 01 00 02 00 00 00 0A\r>',
      );
      expect(res.length, equals(1));
      expect(res.first.mid, equals(0xA2));
      expect(res.first.componentEn, equals('Misfire Cylinder 1'));
      expect(res.first.value, equals(2.0));
      expect(res.first.maxLimit, equals(10.0));
      expect(res.first.passed, isTrue);

      // Out-of-range test -> FAIL
      final failRes = ObdParser.parseMode06Results(
        '46 A3 0B 01 00 0F 00 00 00 0A\r>',
      );
      expect(failRes.first.passed, isFalse);
    });

    test('decodes Mode 09 VIN, Calibration ID and CVN', () {
      // ASCII "JHMFD16509S200816"
      const vinHex =
          '49 02 01 4A 48 4D 46 44 31 36 35 30 39 53 32 30 30 38 31 36';
      expect(ObdParser.parseVehicleInfoVin(vinHex), equals('JHMFD16509S200816'));

      const calHex = '49 04 01 33 37 38 30 35 2D 52 4E 41';
      expect(ObdParser.parseCalibrationId(calHex), equals('37805-RNA'));

      const cvnHex = '49 06 01 A4 B2 9C 1F';
      expect(ObdParser.parseCvn(cvnHex), equals('A4B29C1F'));
    });

    test('parses CAN Multi-PID 010C0D11 responses (ISO-TP & single-line)', () {
      // ISO-TP multi-frame with standalone 3-digit length header `008`
      const isoTp = '008\r0: 41 0C 0B B8 0D 3C\r1: 11 26 00 00 00 00 00\r>';
      final parsedIso = ObdParser.parseMultiPid010C0D11(isoTp);
      expect(parsedIso, isNotNull);
      expect(parsedIso!.rpm, closeTo(750.0, 0.01));
      expect(parsedIso.speedKmh, closeTo(60.0, 0.01));
      expect(parsedIso.throttlePct, closeTo(14.9, 0.2));

      // Single-line compact/spaced reply
      final parsedSingle =
          ObdParser.parseMultiPid010C0D11('41 0C 1F 40 0D 64 11 80\r>');
      expect(parsedSingle, isNotNull);
      expect(parsedSingle!.rpm, closeTo(2000.0, 0.01));
      expect(parsedSingle.speedKmh, closeTo(100.0, 0.01));
      expect(parsedSingle.throttlePct, closeTo(50.2, 0.2));

      // Unsupported / error responses must return null for fallback
      expect(ObdParser.parseMultiPid010C0D11('NO DATA\r>'), isNull);
      expect(ObdParser.parseMultiPid010C0D11('ERROR\r>'), isNull);
      expect(ObdParser.parseMultiPid010C0D11('?\r>'), isNull);
    });
  });
}
