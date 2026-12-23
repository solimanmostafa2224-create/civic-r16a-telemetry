import 'package:civic_r16a_telemetry/models/diagnostic_models.dart';
import 'package:civic_r16a_telemetry/models/maintenance_models.dart';
import 'package:civic_r16a_telemetry/models/telemetry_data.dart';
import 'package:civic_r16a_telemetry/services/obd_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Maintenance & Trip calculations (260,000 km Civic R16A baseline)', () {
    test('default 5 Civic maintenance items start at 260,000 km', () {
      final items = MaintenanceItem.defaults();
      expect(items.length, equals(5));
      for (final item in items) {
        expect(item.lastServiceKm, equals(260000));
        expect(item.kmSinceService(260000), equals(0));
        expect(item.statusLevel(260000), equals(HealthSeverity.healthy));
      }

      final oil = items.firstWhere((e) => e.id == 'engine_oil');
      expect(oil.intervalKm, equals(10000));
      expect(oil.statusLevel(268000), equals(HealthSeverity.warning));
      expect(oil.statusLevel(269700), equals(HealthSeverity.critical));
      expect(oil.remainingKm(268000), equals(2000));
    });

    test('trip fuel cost EGP calculation works accurately', () {
      final cost = TripSession.calculateCostEgp(
        distanceKm: 120,
        avgKmPerL: 12,
        fuelPriceEgp: 15.25,
      );
      expect(cost, closeTo(152.5, 0.01));
    });

    test('backup payload round-trip JSON serialization preserves all records', () {
      final original = CivicBackupPayload(
        exportedAt: DateTime(2026, 12, 23, 19, 0),
        odometerKm: 263450,
        fuelPriceEgp: 15.5,
        maintenanceItems: MaintenanceItem.defaults(baselineKm: 260000),
        faultHistory: [
          FaultHistoryEntry(
            code: 'P0420',
            category: DtcCategory.pending,
            titleEn: 'Catalyst System Efficiency Below Threshold',
            titleAr: 'كفاءة علبة البيئة أقل من الحد الطبيعي',
            detectedAt: DateTime(2026, 12, 20),
          ),
        ],
        tripHistory: [
          TripSession(
            id: 't1',
            startedAt: DateTime(2026, 12, 22, 8, 0),
            endedAt: DateTime(2026, 12, 22, 8, 45),
            distanceKm: 32.5,
            durationSec: 2700,
            avgKmPerL: 13.0,
            fuelPriceEgp: 15.5,
            estimatedCostEgp: 38.75,
          ),
        ],
        best0To100Runs: [
          AccelerationRun(
            id: 'r1',
            seconds: 9.82,
            recordedAt: DateTime(2026, 12, 21),
          ),
        ],
      );

      final decoded = CivicBackupPayload.fromJson(original.toJson());
      expect(decoded.odometerKm, equals(263450));
      expect(decoded.maintenanceItems.length, equals(5));
      expect(decoded.faultHistory.first.code, equals('P0420'));
      expect(decoded.tripHistory.first.distanceKm, closeTo(32.5, 0.01));
      expect(decoded.best0To100Runs.first.seconds, closeTo(9.82, 0.01));
    });
  });

  group('Civic R16A Health Score & Battery Verdict', () {
    test('healthy telemetry scores >= 95%', () {
      final snap = TelemetrySnapshot(
        timestamp: DateTime.now(),
        rpm: 800,
        coolantC: 90,
        voltageV: 14.1,
        ltftPct: 1.5,
        o2B1S1V: 0.45,
        o2B1S2V: 0.70,
      );
      final report = ObdParser.evaluateEngineHealth(
        snapshot: snap,
        activeDtcCount: 0,
        o2S1Range: 0.65,
      );
      expect(report.score, greaterThanOrEqualTo(95));
      expect(report.severity, equals(HealthSeverity.healthy));
    });

    test('overheat + undercharge triggers critical severity', () {
      final snap = TelemetrySnapshot(
        timestamp: DateTime.now(),
        rpm: 1500,
        coolantC: 104,
        voltageV: 11.7,
        ltftPct: 15.5,
        o2B1S1V: 0.45,
        o2B1S2V: 0.70,
      );
      final report = ObdParser.evaluateEngineHealth(
        snapshot: snap,
        activeDtcCount: 2,
      );
      expect(report.severity, equals(HealthSeverity.critical));
      expect(report.score, lessThan(60));

      final battery = ObdParser.evaluateBatteryAlternator(
        currentVoltage: 11.7,
        minCrankingVoltage: 9.2,
        avgRunningVoltage: 11.7,
        rpm: 1500,
      );
      expect(battery.severity, equals(HealthSeverity.critical));
    });
  });
}
