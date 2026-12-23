import 'diagnostic_models.dart';
import 'telemetry_data.dart';

const double kCivicBaselineOdometerKm = 260000.0;
const double kDefaultFuelPriceEgp = 15.25;

class MaintenanceItem {
  final String id;
  final String titleEn;
  final String titleAr;
  final double intervalKm;
  final double lastServiceKm;

  const MaintenanceItem({
    required this.id,
    required this.titleEn,
    required this.titleAr,
    required this.intervalKm,
    required this.lastServiceKm,
  });

  double kmSinceService(double currentOdometerKm) {
    final diff = currentOdometerKm - lastServiceKm;
    return diff < 0 ? 0 : diff;
  }

  double remainingKm(double currentOdometerKm) {
    return (lastServiceKm + intervalKm) - currentOdometerKm;
  }

  double progressRatio(double currentOdometerKm) {
    if (intervalKm <= 0) return 0;
    return (kmSinceService(currentOdometerKm) / intervalKm).clamp(0.0, 1.0);
  }

  HealthSeverity statusLevel(double currentOdometerKm) {
    final ratio = kmSinceService(currentOdometerKm) / intervalKm;
    if (ratio >= 0.95) return HealthSeverity.critical;
    if (ratio >= 0.75) return HealthSeverity.warning;
    return HealthSeverity.healthy;
  }

  MaintenanceItem copyWith({double? lastServiceKm}) {
    return MaintenanceItem(
      id: id,
      titleEn: titleEn,
      titleAr: titleAr,
      intervalKm: intervalKm,
      lastServiceKm: lastServiceKm ?? this.lastServiceKm,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'titleEn': titleEn,
        'titleAr': titleAr,
        'intervalKm': intervalKm,
        'lastServiceKm': lastServiceKm,
      };

  factory MaintenanceItem.fromJson(Map<String, dynamic> json) {
    return MaintenanceItem(
      id: json['id'] as String? ?? 'unknown',
      titleEn: json['titleEn'] as String? ?? 'Service Item',
      titleAr: json['titleAr'] as String? ?? 'بند صيانة',
      intervalKm: (json['intervalKm'] as num?)?.toDouble() ?? 10000,
      lastServiceKm: (json['lastServiceKm'] as num?)?.toDouble() ??
          kCivicBaselineOdometerKm,
    );
  }

  static List<MaintenanceItem> defaults({
    double baselineKm = kCivicBaselineOdometerKm,
  }) =>
      [
        MaintenanceItem(
          id: 'engine_oil',
          titleEn: 'Engine Oil & Filter',
          titleAr: 'زيت المحرك والفلتر',
          intervalKm: 10000,
          lastServiceKm: baselineKm,
        ),
        MaintenanceItem(
          id: 'atf_dw1',
          titleEn: 'Honda ATF DW-1 Transmission Fluid',
          titleAr: 'زيت الفتيس',
          intervalKm: 40000,
          lastServiceKm: baselineKm,
        ),
        MaintenanceItem(
          id: 'spark_plugs',
          titleEn: 'NGK Iridium Spark Plugs',
          titleAr: 'بوجيهات إيريديوم',
          intervalKm: 40000,
          lastServiceKm: baselineKm,
        ),
        MaintenanceItem(
          id: 'filters',
          titleEn: 'Air & Cabin Filters',
          titleAr: 'فلتر الهواء والتكييف',
          intervalKm: 15000,
          lastServiceKm: baselineKm,
        ),
        MaintenanceItem(
          id: 'front_brakes',
          titleEn: 'Front Brake Pads',
          titleAr: 'تيل فرامل أمامي',
          intervalKm: 30000,
          lastServiceKm: baselineKm,
        ),
      ];
}

class TripSession {
  final String id;
  final DateTime startedAt;
  final DateTime endedAt;
  final double distanceKm;
  final int durationSec;
  final double avgKmPerL;
  final double fuelPriceEgp;
  final double estimatedCostEgp;

  const TripSession({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.distanceKm,
    required this.durationSec,
    required this.avgKmPerL,
    required this.fuelPriceEgp,
    required this.estimatedCostEgp,
  });

  static double calculateCostEgp({
    required double distanceKm,
    required double avgKmPerL,
    required double fuelPriceEgp,
  }) {
    if (distanceKm <= 0 || avgKmPerL <= 0 || fuelPriceEgp <= 0) return 0;
    return (distanceKm / avgKmPerL) * fuelPriceEgp;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'startedAt': startedAt.toIso8601String(),
        'endedAt': endedAt.toIso8601String(),
        'distanceKm': distanceKm,
        'durationSec': durationSec,
        'avgKmPerL': avgKmPerL,
        'fuelPriceEgp': fuelPriceEgp,
        'estimatedCostEgp': estimatedCostEgp,
      };

  factory TripSession.fromJson(Map<String, dynamic> json) {
    return TripSession(
      id: json['id'] as String? ?? DateTime.now().millisecondsSinceEpoch.toString(),
      startedAt: DateTime.tryParse(json['startedAt'] as String? ?? '') ??
          DateTime.now(),
      endedAt: DateTime.tryParse(json['endedAt'] as String? ?? '') ??
          DateTime.now(),
      distanceKm: (json['distanceKm'] as num?)?.toDouble() ?? 0,
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
      avgKmPerL: (json['avgKmPerL'] as num?)?.toDouble() ?? 0,
      fuelPriceEgp: (json['fuelPriceEgp'] as num?)?.toDouble() ??
          kDefaultFuelPriceEgp,
      estimatedCostEgp: (json['estimatedCostEgp'] as num?)?.toDouble() ?? 0,
    );
  }
}

class AccelerationRun {
  final String id;
  final double seconds;
  final DateTime recordedAt;
  final bool isDemo;

  const AccelerationRun({
    required this.id,
    required this.seconds,
    required this.recordedAt,
    this.isDemo = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'seconds': seconds,
        'recordedAt': recordedAt.toIso8601String(),
        'isDemo': isDemo,
      };

  factory AccelerationRun.fromJson(Map<String, dynamic> json) {
    return AccelerationRun(
      id: json['id'] as String? ?? DateTime.now().millisecondsSinceEpoch.toString(),
      seconds: (json['seconds'] as num?)?.toDouble() ?? 0,
      recordedAt: DateTime.tryParse(json['recordedAt'] as String? ?? '') ??
          DateTime.now(),
      isDemo: json['isDemo'] as bool? ?? false,
    );
  }
}

class CivicBackupPayload {
  final int version;
  final DateTime exportedAt;
  final double odometerKm;
  final double fuelPriceEgp;
  final List<MaintenanceItem> maintenanceItems;
  final List<FaultHistoryEntry> faultHistory;
  final List<TripSession> tripHistory;
  final List<AccelerationRun> best0To100Runs;

  const CivicBackupPayload({
    this.version = 1,
    required this.exportedAt,
    required this.odometerKm,
    required this.fuelPriceEgp,
    required this.maintenanceItems,
    required this.faultHistory,
    required this.tripHistory,
    required this.best0To100Runs,
  });

  Map<String, dynamic> toJson() => {
        'app': 'civic_r16a_telemetry',
        'version': version,
        'exportedAt': exportedAt.toIso8601String(),
        'odometerKm': odometerKm,
        'fuelPriceEgp': fuelPriceEgp,
        'maintenanceItems': maintenanceItems.map((e) => e.toJson()).toList(),
        'faultHistory': faultHistory.map((e) => e.toJson()).toList(),
        'tripHistory': tripHistory.map((e) => e.toJson()).toList(),
        'best0To100Runs': best0To100Runs.map((e) => e.toJson()).toList(),
      };

  factory CivicBackupPayload.fromJson(Map<String, dynamic> json) {
    final appTag = json['app'] as String?;
    if (appTag != null && appTag != 'civic_r16a_telemetry') {
      throw const FormatException('Invalid backup file signature');
    }

    final rawMaint = json['maintenanceItems'] as List<dynamic>? ?? const [];
    final rawFaults = json['faultHistory'] as List<dynamic>? ?? const [];
    final rawTrips = json['tripHistory'] as List<dynamic>? ?? const [];
    final rawRuns = json['best0To100Runs'] as List<dynamic>? ?? const [];

    return CivicBackupPayload(
      version: (json['version'] as num?)?.toInt() ?? 1,
      exportedAt: DateTime.tryParse(json['exportedAt'] as String? ?? '') ??
          DateTime.now(),
      odometerKm:
          (json['odometerKm'] as num?)?.toDouble() ?? kCivicBaselineOdometerKm,
      fuelPriceEgp:
          (json['fuelPriceEgp'] as num?)?.toDouble() ?? kDefaultFuelPriceEgp,
      maintenanceItems: rawMaint
          .map((e) => MaintenanceItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      faultHistory: rawFaults
          .map((e) => FaultHistoryEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      tripHistory: rawTrips
          .map((e) => TripSession.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      best0To100Runs: rawRuns
          .map((e) => AccelerationRun.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }
}
