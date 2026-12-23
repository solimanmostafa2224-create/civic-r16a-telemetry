/// Tracks session Min / Avg / Max statistics for a live OBD2 sensor.
class SensorStat {
  double? min;
  double? max;
  double? latest;
  double _sum = 0;
  int count = 0;

  double? get avg => count == 0 ? null : _sum / count;

  void update(double value) {
    if (!value.isFinite) return;
    latest = value;
    if (min == null || value < min!) min = value;
    if (max == null || value > max!) max = value;
    _sum += value;
    count++;
  }

  void reset() {
    min = null;
    max = null;
    latest = null;
    _sum = 0;
    count = 0;
  }
}

/// Severity classification used across gauges, battery verdicts, and alerts.
enum HealthSeverity { healthy, warning, critical }

/// Immutable snapshot of all Civic R16A live telemetry metrics.
class TelemetrySnapshot {
  final DateTime timestamp;
  final double? rpm; // 01 0C
  final double? speedKmh; // 01 0D
  final double? coolantC; // 01 05
  final double? iatC; // 01 0F
  final double? engineLoadPct; // 01 04
  final double? throttlePct; // 01 11
  final double? mafGps; // 01 10
  final double? mapKpa; // 01 0B
  final double? fuelLPer100Km;
  final double? fuelKmPerL;
  final double? litersPerHour;
  final double? voltageV; // ATRV
  final double? stftPct; // 01 06
  final double? ltftPct; // 01 07
  final double? timingAdvanceDeg; // 01 0E
  final double? o2B1S1V; // 01 14
  final double? o2B1S2V; // 01 15
  final int? runTimeSec; // 01 1F
  final int? milDistanceKm; // 01 21
  final int? sinceClearDistanceKm; // 01 31

  const TelemetrySnapshot({
    required this.timestamp,
    this.rpm,
    this.speedKmh,
    this.coolantC,
    this.iatC,
    this.engineLoadPct,
    this.throttlePct,
    this.mafGps,
    this.mapKpa,
    this.fuelLPer100Km,
    this.fuelKmPerL,
    this.litersPerHour,
    this.voltageV,
    this.stftPct,
    this.ltftPct,
    this.timingAdvanceDeg,
    this.o2B1S1V,
    this.o2B1S2V,
    this.runTimeSec,
    this.milDistanceKm,
    this.sinceClearDistanceKm,
  });

  factory TelemetrySnapshot.empty() =>
      TelemetrySnapshot(timestamp: DateTime.now());

  TelemetrySnapshot copyWith({
    DateTime? timestamp,
    double? rpm,
    double? speedKmh,
    double? coolantC,
    double? iatC,
    double? engineLoadPct,
    double? throttlePct,
    double? mafGps,
    double? mapKpa,
    double? fuelLPer100Km,
    double? fuelKmPerL,
    double? litersPerHour,
    double? voltageV,
    double? stftPct,
    double? ltftPct,
    double? timingAdvanceDeg,
    double? o2B1S1V,
    double? o2B1S2V,
    int? runTimeSec,
    int? milDistanceKm,
    int? sinceClearDistanceKm,
  }) {
    return TelemetrySnapshot(
      timestamp: timestamp ?? this.timestamp,
      rpm: rpm ?? this.rpm,
      speedKmh: speedKmh ?? this.speedKmh,
      coolantC: coolantC ?? this.coolantC,
      iatC: iatC ?? this.iatC,
      engineLoadPct: engineLoadPct ?? this.engineLoadPct,
      throttlePct: throttlePct ?? this.throttlePct,
      mafGps: mafGps ?? this.mafGps,
      mapKpa: mapKpa ?? this.mapKpa,
      fuelLPer100Km: fuelLPer100Km ?? this.fuelLPer100Km,
      fuelKmPerL: fuelKmPerL ?? this.fuelKmPerL,
      litersPerHour: litersPerHour ?? this.litersPerHour,
      voltageV: voltageV ?? this.voltageV,
      stftPct: stftPct ?? this.stftPct,
      ltftPct: ltftPct ?? this.ltftPct,
      timingAdvanceDeg: timingAdvanceDeg ?? this.timingAdvanceDeg,
      o2B1S1V: o2B1S1V ?? this.o2B1S1V,
      o2B1S2V: o2B1S2V ?? this.o2B1S2V,
      runTimeSec: runTimeSec ?? this.runTimeSec,
      milDistanceKm: milDistanceKm ?? this.milDistanceKm,
      sinceClearDistanceKm: sinceClearDistanceKm ?? this.sinceClearDistanceKm,
    );
  }

  /// Fetches a numeric metric value by sensor key (used for charts & stats).
  double? valueForKey(String key) {
    switch (key) {
      case 'rpm':
        return rpm;
      case 'speed':
        return speedKmh;
      case 'coolant':
        return coolantC;
      case 'iat':
        return iatC;
      case 'load':
        return engineLoadPct;
      case 'throttle':
        return throttlePct;
      case 'maf':
        return mafGps;
      case 'map':
        return mapKpa;
      case 'fuel':
        return fuelLPer100Km;
      case 'kmpl':
        return fuelKmPerL;
      case 'voltage':
        return voltageV;
      case 'stft':
        return stftPct;
      case 'ltft':
        return ltftPct;
      case 'timing':
        return timingAdvanceDeg;
      case 'o2s1':
        return o2B1S1V;
      case 'o2s2':
        return o2B1S2V;
      case 'runtime':
        return runTimeSec?.toDouble();
      case 'milDist':
        return milDistanceKm?.toDouble();
      case 'clearDist':
        return sinceClearDistanceKm?.toDouble();
      default:
        return null;
    }
  }
}

/// Battery cranking drop & alternator charging stability verdict.
class BatteryAlternatorStatus {
  final double? currentVoltage;
  final double? minCrankingVoltage;
  final double? avgRunningVoltage;
  final String verdictEn;
  final String verdictAr;
  final HealthSeverity severity;

  const BatteryAlternatorStatus({
    this.currentVoltage,
    this.minCrankingVoltage,
    this.avgRunningVoltage,
    required this.verdictEn,
    required this.verdictAr,
    required this.severity,
  });
}

/// Overall Civic R16A health score (0–100%) with component breakdown.
class EngineHealthReport {
  final int score;
  final int coolantScore;
  final int alternatorScore;
  final int fuelTrimScore;
  final int o2Score;
  final int dtcScore;
  final String statusLabelEn;
  final String statusLabelAr;
  final HealthSeverity severity;
  final List<String> recommendationsAr;

  const EngineHealthReport({
    required this.score,
    required this.coolantScore,
    required this.alternatorScore,
    required this.fuelTrimScore,
    required this.o2Score,
    required this.dtcScore,
    required this.statusLabelEn,
    required this.statusLabelAr,
    required this.severity,
    required this.recommendationsAr,
  });
}
