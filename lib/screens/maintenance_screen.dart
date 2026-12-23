import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/maintenance_models.dart';
import '../models/telemetry_data.dart';
import '../services/obd_service.dart';
import '../services/storage_service.dart';
import '../theme/civic_theme.dart';

/// Maintenance Tracker (260,000 km Civic R16A baseline) & Trip Computer with EGP cost.
class MaintenanceScreen extends StatefulWidget {
  final ObdService obdService;
  final StorageService storage;

  const MaintenanceScreen({
    super.key,
    required this.obdService,
    required this.storage,
  });

  @override
  State<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends State<MaintenanceScreen> {
  // Trip tracking state
  bool _tripActive = false;
  DateTime? _tripStart;
  DateTime? _lastSampleAt;
  double _tripDistanceKm = 0;
  double _kmplSum = 0;
  int _kmplCount = 0;
  StreamSubscription<TelemetrySnapshot>? _tripSub;
  Timer? _clockTimer;

  @override
  void dispose() {
    _tripSub?.cancel();
    _clockTimer?.cancel();
    super.dispose();
  }

  void _startTrip() {
    _tripSub?.cancel();
    _clockTimer?.cancel();
    setState(() {
      _tripActive = true;
      _tripStart = DateTime.now();
      _lastSampleAt = DateTime.now();
      _tripDistanceKm = 0;
      _kmplSum = 0;
      _kmplCount = 0;
    });

    _tripSub = widget.obdService.telemetryStream.listen((snap) {
      if (!_tripActive || !mounted) return;
      final now = DateTime.now();
      final dtHours =
          (_lastSampleAt == null ? 0 : now.difference(_lastSampleAt!).inMilliseconds) /
              3600000.0;
      _lastSampleAt = now;

      final speed = snap.speedKmh ?? 0;
      if (dtHours > 0 && dtHours < 0.05 && speed > 0) {
        _tripDistanceKm += speed * dtHours;
      }
      if (snap.fuelKmPerL != null && snap.fuelKmPerL! > 0) {
        _kmplSum += snap.fuelKmPerL!;
        _kmplCount++;
      }
    });

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _tripActive) setState(() {});
    });
  }

  void _stopAndSaveTrip() {
    _tripSub?.cancel();
    _clockTimer?.cancel();
    final started = _tripStart ?? DateTime.now();
    final ended = DateTime.now();
    final durationSec = ended.difference(started).inSeconds;
    final avgKmpl = _kmplCount > 0 ? (_kmplSum / _kmplCount) : 11.5;
    final price = widget.storage.fuelPriceEgp;
    final cost = TripSession.calculateCostEgp(
      distanceKm: _tripDistanceKm,
      avgKmPerL: avgKmpl,
      fuelPriceEgp: price,
    );

    if (_tripDistanceKm > 0.01 || durationSec >= 5) {
      widget.storage.addTripSession(
        TripSession(
          id: ended.millisecondsSinceEpoch.toString(),
          startedAt: started,
          endedAt: ended,
          distanceKm: _tripDistanceKm,
          durationSec: durationSec,
          avgKmPerL: avgKmpl,
          fuelPriceEgp: price,
          estimatedCostEgp: cost,
        ),
      );
    }

    setState(() => _tripActive = false);
  }

  Future<void> _showUpdateOdometerDialog() async {
    final current = widget.storage.odometerKm;
    final controller = TextEditingController(text: current.toStringAsFixed(0));

    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Update Odometer (km)',
          style: CivicTheme.telemetryNumber(size: 20),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              style: CivicTheme.gaugeOrbitron(
                size: 22,
                color: CivicTheme.civicBlue,
              ),
              decoration: const InputDecoration(
                labelText: 'Odometer Reading (km)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final delta in [50, 100, 500])
                  OutlinedButton(
                    onPressed: () {
                      final v = double.tryParse(controller.text) ?? current;
                      controller.text = (v + delta).toStringAsFixed(0);
                    },
                    child: Text('+$delta'),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final parsed = double.tryParse(controller.text.trim());
              if (parsed != null && parsed >= 0) {
                Navigator.pop(ctx, parsed);
              }
            },
            child: const Text('SAVE'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (result != null) {
      widget.storage.odometerKm = result;
    }
  }

  Future<void> _showFuelPriceDialog() async {
    final controller = TextEditingController(
      text: widget.storage.fuelPriceEgp.toStringAsFixed(2),
    );
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Fuel Price (EGP / Liter)',
          style: CivicTheme.telemetryNumber(size: 20),
        ),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: CivicTheme.gaugeOrbitron(size: 22, color: CivicTheme.emeraldHealthy),
          decoration: const InputDecoration(
            labelText: 'سعر لتر البنزين (جنيه مصري)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final parsed = double.tryParse(controller.text.trim());
              if (parsed != null && parsed > 0) {
                Navigator.pop(ctx, parsed);
              }
            },
            child: const Text('SAVE'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null) {
      widget.storage.fuelPriceEgp = result;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.storage.dataVersion,
      builder: (context, _, _) {
        final odometer = widget.storage.odometerKm;
        final items = widget.storage.maintenanceItems;
        final trips = widget.storage.tripHistory;
        final fuelPrice = widget.storage.fuelPriceEgp;

        return SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Odometer Header
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: CivicTheme.cardDecoration(
                    borderColor: CivicTheme.civicBlue.withValues(alpha: 0.45),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'CIVIC R16A ODOMETER • عداد المسافة',
                              style: CivicTheme.labelEn(
                                size: 11.5,
                                color: CivicTheme.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${odometer.toStringAsFixed(0)} km',
                              style: CivicTheme.gaugeOrbitron(
                                size: 26,
                                color: CivicTheme.civicBlue,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _showUpdateOdometerDialog,
                        icon: const Icon(Icons.add_road, size: 18),
                        label: const Text('Update +'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Maintenance Items
                ...items.map((item) => _maintenanceCard(item, odometer)),
                const SizedBox(height: 12),
                // Trip Computer
                _buildTripComputerCard(fuelPrice),
                const SizedBox(height: 12),
                // Trip History
                _buildTripHistoryCard(trips),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _maintenanceCard(MaintenanceItem item, double odometer) {
    final ratio = item.progressRatio(odometer);
    final used = item.kmSinceService(odometer);
    final remaining = item.remainingKm(odometer);
    final severity = item.statusLevel(odometer);

    final color = switch (severity) {
      HealthSeverity.healthy => CivicTheme.emeraldHealthy,
      HealthSeverity.warning => CivicTheme.amberWarn,
      HealthSeverity.critical => CivicTheme.typeRRed,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: CivicTheme.cardDecoration(
        borderColor: color.withValues(alpha: 0.35),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.titleEn,
                      style: CivicTheme.telemetryNumber(size: 16.5),
                    ),
                    Text(
                      item.titleAr,
                      textDirection: TextDirection.rtl,
                      style: CivicTheme.arabic(
                        size: 12,
                        color: CivicTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(
                        'Reset Service Interval?',
                        style: CivicTheme.telemetryNumber(size: 18),
                      ),
                      content: Text(
                        'Mark "${item.titleEn}" as serviced at ${odometer.toStringAsFixed(0)} km?',
                        style: CivicTheme.labelEn(
                          size: 13.5,
                          color: CivicTheme.textSecondary,
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        ElevatedButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Reset'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    widget.storage.resetMaintenanceItem(item.id);
                  }
                },
                child: const Text('Reset'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 8,
              backgroundColor: const Color(0xFF1A202C),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Used: ${used.toStringAsFixed(0)} / ${item.intervalKm.toStringAsFixed(0)} km',
                style: CivicTheme.labelEn(
                  size: 11.5,
                  color: CivicTheme.textSecondary,
                ),
              ),
              Text(
                remaining >= 0
                    ? '${remaining.toStringAsFixed(0)} km left'
                    : 'OVERDUE ${remaining.abs().toStringAsFixed(0)} km',
                style: CivicTheme.labelEn(
                  size: 12,
                  color: color,
                  weight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTripComputerCard(double fuelPrice) {
    final elapsedSec = _tripStart == null || !_tripActive
        ? 0
        : DateTime.now().difference(_tripStart!).inSeconds;
    final avgKmpl = _kmplCount > 0 ? (_kmplSum / _kmplCount) : 0.0;
    final estCost = TripSession.calculateCostEgp(
      distanceKm: _tripDistanceKm,
      avgKmPerL: avgKmpl > 0 ? avgKmpl : 11.5,
      fuelPriceEgp: fuelPrice,
    );

    String fmtDur(int sec) {
      final m = sec ~/ 60;
      final s = sec % 60;
      return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CivicTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                'TRIP COMPUTER & FUEL COST',
                style: CivicTheme.labelEn(size: 12, color: CivicTheme.civicBlue),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: _showFuelPriceDialog,
                    icon: const Icon(Icons.local_gas_station, size: 16),
                    label: Text('${fuelPrice.toStringAsFixed(2)} EGP/L'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _tripActive
                          ? CivicTheme.typeRRed
                          : CivicTheme.emeraldHealthy,
                      foregroundColor: CivicTheme.bgObsidian,
                    ),
                    onPressed: _tripActive ? _stopAndSaveTrip : _startTrip,
                    icon: Icon(
                      _tripActive ? Icons.stop : Icons.play_arrow,
                      size: 18,
                    ),
                    label: Text(_tripActive ? 'STOP & SAVE' : 'START TRIP'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _tripStat('DISTANCE', '${_tripDistanceKm.toStringAsFixed(2)} km'),
              _tripStat('DURATION', fmtDur(elapsedSec)),
              _tripStat('AVG ECON', avgKmpl > 0 ? '${avgKmpl.toStringAsFixed(1)} km/L' : '--'),
              _tripStat('EST. COST', '${estCost.toStringAsFixed(1)} EGP'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tripStat(String label, String val) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: CivicTheme.labelEn(size: 10, color: CivicTheme.textMuted),
          ),
          Text(
            val,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: CivicTheme.telemetryNumber(size: 16, color: CivicTheme.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _buildTripHistoryCard(List<TripSession> trips) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CivicTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'SAVED TRIP HISTORY',
            style: CivicTheme.labelEn(size: 12, color: CivicTheme.textSecondary),
          ),
          const SizedBox(height: 8),
          if (trips.isEmpty)
            Text(
              'No saved trips yet. Press "START TRIP" before driving to log distance, economy, and EGP cost.',
              style: CivicTheme.labelEn(size: 12.5, color: CivicTheme.textMuted),
            )
          else
            ...trips.take(15).map((t) {
              final date =
                  '${t.startedAt.year}-${t.startedAt.month.toString().padLeft(2, '0')}-${t.startedAt.day.toString().padLeft(2, '0')}';
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(10),
                decoration: CivicTheme.cardDecoration(
                  bgColor: CivicTheme.bgObsidian,
                  radius: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '$date • ${t.distanceKm.toStringAsFixed(2)} km',
                      style: CivicTheme.telemetryNumber(size: 14.5),
                    ),
                    Text(
                      '${t.avgKmPerL.toStringAsFixed(1)} km/L • ${t.estimatedCostEgp.toStringAsFixed(1)} EGP',
                      style: CivicTheme.labelEn(
                        size: 12,
                        color: CivicTheme.emeraldHealthy,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
