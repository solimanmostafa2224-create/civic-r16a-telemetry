import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

import '../models/diagnostic_models.dart';
import '../models/maintenance_models.dart';
import 'obd_service.dart';

/// Lightweight offline-first Hive CE storage (single box, JSON records, zero codegen).
class StorageService {
  static const String boxName = 'civic_r16a_storage';

  static const String _kOdometer = 'odometer_km';
  static const String _kFuelPrice = 'fuel_price_egp';
  static const String _kMaintenance = 'maintenance_items';
  static const String _kFaultHistory = 'fault_history';
  static const String _kTripHistory = 'trip_history';
  static const String _kBestRuns = 'best_runs';
  static const String _kVoiceAlerts = 'voice_alerts_enabled';
  static const String _kProtocolPreference = 'obd_protocol_preference';
  static const String _kTimingMode = 'obd_timing_mode';

  Box<String>? _box;
  final ValueNotifier<int> dataVersion = ValueNotifier<int>(0);

  // In-memory fallback used if unit/widget tests don't initialize Hive disk storage.
  final Map<String, String> _memory = {};

  Future<void> init() async {
    await Hive.initFlutter();
    _box = await Hive.openBox<String>(boxName);
    _seedDefaultsIfNeeded();
  }

  Future<void> initForTest(String directoryPath) async {
    Hive.init(directoryPath);
    _box = await Hive.openBox<String>(boxName);
    _seedDefaultsIfNeeded();
  }

  void _seedDefaultsIfNeeded() {
    if (_read(_kOdometer) == null) {
      _write(_kOdometer, kCivicBaselineOdometerKm.toString());
    }
    if (_read(_kFuelPrice) == null) {
      _write(_kFuelPrice, kDefaultFuelPriceEgp.toString());
    }
    if (_read(_kMaintenance) == null) {
      final defaults = MaintenanceItem.defaults(baselineKm: odometerKm);
      _write(_kMaintenance, jsonEncode(defaults.map((e) => e.toJson()).toList()));
    }
  }

  String? _read(String key) => _box != null ? _box!.get(key) : _memory[key];

  void _write(String key, String value) {
    if (_box != null) {
      _box!.put(key, value);
    } else {
      _memory[key] = value;
    }
    dataVersion.value++;
  }

  double get odometerKm {
    final raw = _read(_kOdometer);
    return double.tryParse(raw ?? '') ?? kCivicBaselineOdometerKm;
  }

  set odometerKm(double value) {
    _write(_kOdometer, value.clamp(0, 2000000).toStringAsFixed(1));
  }

  double get fuelPriceEgp {
    final raw = _read(_kFuelPrice);
    return double.tryParse(raw ?? '') ?? kDefaultFuelPriceEgp;
  }

  set fuelPriceEgp(double value) {
    _write(_kFuelPrice, value.clamp(0.1, 500).toStringAsFixed(2));
  }

  bool get voiceAlertsEnabled {
    final raw = _read(_kVoiceAlerts);
    if (raw == null) return true;
    return raw == 'true';
  }

  set voiceAlertsEnabled(bool enabled) {
    _write(_kVoiceAlerts, enabled ? 'true' : 'false');
  }

  ObdProtocolPreference get obdProtocolPreference {
    final raw = _read(_kProtocolPreference);
    return ObdProtocolPreference.values.firstWhere(
      (p) => p.name == raw,
      orElse: () => ObdProtocolPreference.auto,
    );
  }

  set obdProtocolPreference(ObdProtocolPreference preference) {
    _write(_kProtocolPreference, preference.name);
  }

  ObdTimingMode get obdTimingMode {
    final raw = _read(_kTimingMode);
    return ObdTimingMode.values.firstWhere(
      (m) => m.name == raw,
      orElse: () => ObdTimingMode.fastAtst19,
    );
  }

  set obdTimingMode(ObdTimingMode mode) {
    _write(_kTimingMode, mode.name);
  }

  List<MaintenanceItem> get maintenanceItems {
    final raw = _read(_kMaintenance);
    if (raw == null) {
      return MaintenanceItem.defaults(baselineKm: odometerKm);
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => MaintenanceItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return MaintenanceItem.defaults(baselineKm: odometerKm);
    }
  }

  void saveMaintenanceItems(List<MaintenanceItem> items) {
    _write(_kMaintenance, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  void resetMaintenanceItem(String id) {
    final updated = maintenanceItems.map((item) {
      if (item.id == id) {
        return item.copyWith(lastServiceKm: odometerKm);
      }
      return item;
    }).toList();
    saveMaintenanceItems(updated);
  }

  List<FaultHistoryEntry> get faultHistory {
    final raw = _read(_kFaultHistory);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => FaultHistoryEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  void appendFaultHistory(List<DtcCode> dtcs) {
    if (dtcs.isEmpty) return;
    final history = List<FaultHistoryEntry>.from(faultHistory);
    final now = DateTime.now();
    bool changed = false;

    for (final dtc in dtcs) {
      // Avoid duplicating identical DTC entries detected within the same hour
      final recentDup = history.any((h) =>
          h.code == dtc.code &&
          h.category == dtc.category &&
          now.difference(h.detectedAt).inMinutes < 60);
      if (!recentDup) {
        history.insert(
          0,
          FaultHistoryEntry(
            code: dtc.code,
            category: dtc.category,
            titleEn: dtc.titleEn,
            titleAr: dtc.titleAr,
            detectedAt: now,
          ),
        );
        changed = true;
      }
    }

    if (changed) {
      final capped = history.length > 100 ? history.sublist(0, 100) : history;
      _write(_kFaultHistory, jsonEncode(capped.map((e) => e.toJson()).toList()));
    }
  }

  List<TripSession> get tripHistory {
    final raw = _read(_kTripHistory);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => TripSession.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  void addTripSession(TripSession session) {
    final list = List<TripSession>.from(tripHistory);
    list.insert(0, session);
    final capped = list.length > 60 ? list.sublist(0, 60) : list;
    _write(_kTripHistory, jsonEncode(capped.map((e) => e.toJson()).toList()));
  }

  List<AccelerationRun> get bestRuns {
    final raw = _read(_kBestRuns);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => AccelerationRun.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  void addAccelerationRun(AccelerationRun run) {
    final list = List<AccelerationRun>.from(bestRuns)..add(run);
    list.sort((a, b) => a.seconds.compareTo(b.seconds));
    final capped = list.length > 20 ? list.sublist(0, 20) : list;
    _write(_kBestRuns, jsonEncode(capped.map((e) => e.toJson()).toList()));
  }

  CivicBackupPayload buildBackupPayload() {
    return CivicBackupPayload(
      exportedAt: DateTime.now(),
      odometerKm: odometerKm,
      fuelPriceEgp: fuelPriceEgp,
      maintenanceItems: maintenanceItems,
      faultHistory: faultHistory,
      tripHistory: tripHistory,
      best0To100Runs: bestRuns,
    );
  }

  void restoreFromBackup(CivicBackupPayload payload) {
    _write(_kOdometer, payload.odometerKm.toStringAsFixed(1));
    _write(_kFuelPrice, payload.fuelPriceEgp.toStringAsFixed(2));
    _write(
      _kMaintenance,
      jsonEncode(payload.maintenanceItems.map((e) => e.toJson()).toList()),
    );
    _write(
      _kFaultHistory,
      jsonEncode(payload.faultHistory.map((e) => e.toJson()).toList()),
    );
    _write(
      _kTripHistory,
      jsonEncode(payload.tripHistory.map((e) => e.toJson()).toList()),
    );
    _write(
      _kBestRuns,
      jsonEncode(payload.best0To100Runs.map((e) => e.toJson()).toList()),
    );
  }

  void dispose() {
    dataVersion.dispose();
  }
}
