enum DtcCategory { stored, pending, permanent }

extension DtcCategoryLabel on DtcCategory {
  String get labelEn {
    switch (this) {
      case DtcCategory.stored:
        return 'Stored (Mode 03)';
      case DtcCategory.pending:
        return 'Pending (Mode 07)';
      case DtcCategory.permanent:
        return 'Permanent (Mode 0A)';
    }
  }

  String get labelAr {
    switch (this) {
      case DtcCategory.stored:
        return 'مخزّن (حالي)';
      case DtcCategory.pending:
        return 'قيد الانتظار';
      case DtcCategory.permanent:
        return 'دائم';
    }
  }
}

class DtcCode {
  final String code;
  final DtcCategory category;
  final String titleEn;
  final String titleAr;
  final String adviceAr;

  const DtcCode({
    required this.code,
    required this.category,
    required this.titleEn,
    required this.titleAr,
    required this.adviceAr,
  });
}

class FreezeFrameData {
  final String? dtcCode;
  final double? rpm;
  final double? speedKmh;
  final double? coolantC;
  final double? engineLoadPct;
  final DateTime capturedAt;

  const FreezeFrameData({
    this.dtcCode,
    this.rpm,
    this.speedKmh,
    this.coolantC,
    this.engineLoadPct,
    required this.capturedAt,
  });

  bool get hasData =>
      dtcCode != null ||
      rpm != null ||
      speedKmh != null ||
      coolantC != null ||
      engineLoadPct != null;
}

enum ReadinessState { ready, notReady, notApplicable }

class ReadinessMonitor {
  final String nameEn;
  final String nameAr;
  final ReadinessState state;

  const ReadinessMonitor({
    required this.nameEn,
    required this.nameAr,
    required this.state,
  });
}

class VehicleInfo {
  final String vin;
  final String calibrationId;
  final String cvn;
  final String protocol;

  const VehicleInfo({
    required this.vin,
    required this.calibrationId,
    required this.cvn,
    required this.protocol,
  });

  static const VehicleInfo unknown = VehicleInfo(
    vin: 'N/A',
    calibrationId: 'N/A',
    cvn: 'N/A',
    protocol: 'Auto (ATSP0)',
  );
}

class Mode06TestResult {
  final int mid;
  final int tid;
  final int uasid;
  final String componentEn;
  final String componentAr;
  final String testNameEn;
  final double value;
  final double minLimit;
  final double maxLimit;
  final String unit;
  final bool passed;
  final String rawHex;

  const Mode06TestResult({
    required this.mid,
    required this.tid,
    required this.uasid,
    required this.componentEn,
    required this.componentAr,
    required this.testNameEn,
    required this.value,
    required this.minLimit,
    required this.maxLimit,
    required this.unit,
    required this.passed,
    required this.rawHex,
  });

  String get midHex => '0x${mid.toRadixString(16).toUpperCase().padLeft(2, '0')}';
  String get tidHex => '0x${tid.toRadixString(16).toUpperCase().padLeft(2, '0')}';
}

class FaultHistoryEntry {
  final String code;
  final DtcCategory category;
  final String titleEn;
  final String titleAr;
  final DateTime detectedAt;

  const FaultHistoryEntry({
    required this.code,
    required this.category,
    required this.titleEn,
    required this.titleAr,
    required this.detectedAt,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'category': category.name,
        'titleEn': titleEn,
        'titleAr': titleAr,
        'detectedAt': detectedAt.toIso8601String(),
      };

  factory FaultHistoryEntry.fromJson(Map<String, dynamic> json) {
    final catName = json['category'] as String? ?? 'stored';
    final category = DtcCategory.values.firstWhere(
      (c) => c.name == catName,
      orElse: () => DtcCategory.stored,
    );
    return FaultHistoryEntry(
      code: json['code'] as String? ?? 'P0000',
      category: category,
      titleEn: json['titleEn'] as String? ?? 'Unknown Fault',
      titleAr: json['titleAr'] as String? ?? 'عطل غير معروف',
      detectedAt: DateTime.tryParse(json['detectedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

class DiagnosticScanResult {
  final List<DtcCode> storedDtcs;
  final List<DtcCode> pendingDtcs;
  final List<DtcCode> permanentDtcs;
  final FreezeFrameData? freezeFrame;
  final List<ReadinessMonitor> readinessMonitors;
  final VehicleInfo vehicleInfo;
  final DateTime scannedAt;

  const DiagnosticScanResult({
    this.storedDtcs = const [],
    this.pendingDtcs = const [],
    this.permanentDtcs = const [],
    this.freezeFrame,
    this.readinessMonitors = const [],
    this.vehicleInfo = VehicleInfo.unknown,
    required this.scannedAt,
  });

  List<DtcCode> get allDtcs => [...storedDtcs, ...pendingDtcs, ...permanentDtcs];
  int get totalCount => allDtcs.length;
}
