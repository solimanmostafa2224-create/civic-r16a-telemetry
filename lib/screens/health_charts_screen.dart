import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sensor_metadata.dart';
import '../models/diagnostic_models.dart';
import '../models/telemetry_data.dart';
import '../services/obd_parser.dart';
import '../services/obd_service.dart';
import '../theme/civic_theme.dart';
import '../widgets/radial_gauges.dart';

/// Engine Health Score, Battery & Alternator Verdict, Mode $06 Pre-CEL Monitor,
/// and Dual-Axis real-time scrolling `fl_chart` (capped strictly to 50 points).
class HealthChartsScreen extends StatefulWidget {
  final ObdService obdService;
  final bool isActive;

  const HealthChartsScreen({
    super.key,
    required this.obdService,
    required this.isActive,
  });

  @override
  State<HealthChartsScreen> createState() => _HealthChartsScreenState();
}

class _HealthChartsScreenState extends State<HealthChartsScreen> {
  StreamSubscription<TelemetrySnapshot>? _streamSub;
  bool _chartPaused = false;
  String _seriesAKey = 'rpm';
  String _seriesBKey = 'coolant';
  List<TelemetrySnapshot> _points = [];

  List<Mode06TestResult> _mode06 = const [];
  bool _loadingMode06 = false;

  @override
  void initState() {
    super.initState();
    _points = List.of(widget.obdService.chartHistory);
    if (widget.isActive) {
      _attachStream();
    }
  }

  @override
  void didUpdateWidget(covariant HealthChartsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _points = List.of(widget.obdService.chartHistory);
      _attachStream();
    } else if (!widget.isActive && oldWidget.isActive) {
      _detachStream();
    }
  }

  void _attachStream() {
    _streamSub?.cancel();
    _streamSub = widget.obdService.telemetryStream.listen((snap) {
      if (!mounted || _chartPaused) return;
      setState(() {
        _points = List.of(widget.obdService.chartHistory);
        if (_points.length > ObdService.maxChartPoints) {
          _points = _points.sublist(_points.length - ObdService.maxChartPoints);
        }
      });
    });
  }

  void _detachStream() {
    _streamSub?.cancel();
    _streamSub = null;
  }

  Future<void> _fetchMode06() async {
    setState(() => _loadingMode06 = true);
    final results = await widget.obdService.readMode06Results();
    if (!mounted) return;
    setState(() {
      _mode06 = results;
      _loadingMode06 = false;
    });
  }

  @override
  void dispose() {
    _detachStream();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snap = widget.obdService.telemetryNotifier.value;
    final s1Stat = widget.obdService.sessionStats['o2s1'];
    final o2Range = (s1Stat?.max != null && s1Stat?.min != null)
        ? s1Stat!.max! - s1Stat.min!
        : null;

    final health = ObdParser.evaluateEngineHealth(
      snapshot: snap,
      activeDtcCount: widget.obdService.activeDtcCount,
      o2S1Range: o2Range,
    );
    final battery = ObdParser.evaluateBatteryAlternator(
      currentVoltage: snap.voltageV,
      minCrankingVoltage: widget.obdService.minCrankingVoltage,
      avgRunningVoltage: widget.obdService.avgRunningVoltage,
      rpm: snap.rpm,
    );

    final isWide = MediaQuery.sizeOf(context).width >= 760;

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isWide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: _healthScoreCard(health)),
                  const SizedBox(width: 10),
                  Expanded(flex: 4, child: _batteryCard(battery)),
                ],
              )
            else ...[
              _healthScoreCard(health),
              const SizedBox(height: 10),
              _batteryCard(battery),
            ],
            const SizedBox(height: 12),
            _buildDualAxisChartCard(),
            const SizedBox(height: 12),
            _buildMode06Section(),
          ],
        ),
      ),
    );
  }

  Widget _healthScoreCard(EngineHealthReport report) {
    final color = switch (report.severity) {
      HealthSeverity.healthy => CivicTheme.emeraldHealthy,
      HealthSeverity.warning => CivicTheme.amberWarn,
      HealthSeverity.critical => CivicTheme.typeRRed,
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CivicTheme.cardDecoration(borderColor: color.withValues(alpha: 0.45)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              HealthScoreRing(score: report.score, size: 96),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CIVIC R16A HEALTH SCORE',
                      style: CivicTheme.labelEn(size: 11, color: CivicTheme.textSecondary),
                    ),
                    Text(
                      report.statusLabelEn,
                      style: CivicTheme.telemetryNumber(size: 20, color: color),
                    ),
                    Text(
                      report.statusLabelAr,
                      textDirection: TextDirection.rtl,
                      style: CivicTheme.arabic(size: 13, color: CivicTheme.textPrimary),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _chip('Coolant ${report.coolantScore}/25'),
                        _chip('Alt ${report.alternatorScore}/20'),
                        _chip('LTFT ${report.fuelTrimScore}/25'),
                        _chip('O2 ${report.o2Score}/15'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: CivicTheme.cardDecoration(
              bgColor: CivicTheme.bgObsidian,
              radius: 10,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: report.recommendationsAr
                  .map((r) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          '• $r',
                          textDirection: TextDirection.rtl,
                          textAlign: TextAlign.right,
                          style: CivicTheme.arabic(
                            size: 12,
                            color: CivicTheme.textSecondary,
                          ),
                        ),
                      ))
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: CivicTheme.bgObsidian,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: CivicTheme.cardBorder),
      ),
      child: Text(
        label,
        style: CivicTheme.labelEn(size: 10.5, color: CivicTheme.civicBlue),
      ),
    );
  }

  Widget _batteryCard(BatteryAlternatorStatus status) {
    final color = switch (status.severity) {
      HealthSeverity.healthy => CivicTheme.emeraldHealthy,
      HealthSeverity.warning => CivicTheme.amberWarn,
      HealthSeverity.critical => CivicTheme.typeRRed,
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CivicTheme.cardDecoration(borderColor: color.withValues(alpha: 0.4)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.battery_charging_full, color: color, size: 22),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'BATTERY & ALTERNATOR',
                  style: CivicTheme.labelEn(size: 12, color: CivicTheme.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _voltCol('NOW', status.currentVoltage, color),
              _voltCol('CRANK MIN', status.minCrankingVoltage, CivicTheme.amberWarn),
              _voltCol('RUN AVG', status.avgRunningVoltage, CivicTheme.civicBlue),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            status.verdictEn,
            style: CivicTheme.telemetryNumber(size: 15, color: color),
          ),
          Text(
            status.verdictAr,
            textDirection: TextDirection.rtl,
            style: CivicTheme.arabic(size: 12, color: CivicTheme.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _voltCol(String label, double? value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: CivicTheme.labelEn(size: 10, color: CivicTheme.textMuted),
        ),
        Text(
          value == null ? '--' : '${value.toStringAsFixed(1)}V',
          style: CivicTheme.telemetryNumber(size: 20, color: color),
        ),
      ],
    );
  }

  Widget _buildDualAxisChartCard() {
    final metaA = CivicSensorCatalog.byKey[_seriesAKey]!;
    final metaB = CivicSensorCatalog.byKey[_seriesBKey]!;

    final spotsA = <FlSpot>[];
    final spotsB = <FlSpot>[];

    double norm(double val, SensorMetadata m) {
      final span = (m.chartMax - m.chartMin);
      if (span <= 0) return 0;
      return (((val - m.chartMin) / span) * 100.0).clamp(0.0, 100.0);
    }

    for (int i = 0; i < _points.length; i++) {
      final a = _points[i].valueForKey(_seriesAKey);
      final b = _points[i].valueForKey(_seriesBKey);
      if (a != null) spotsA.add(FlSpot(i.toDouble(), norm(a, metaA)));
      if (b != null) spotsB.add(FlSpot(i.toDouble(), norm(b, metaB)));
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
                'LIVE DUAL-AXIS TELEMETRY (MAX ${ObdService.maxChartPoints} PTS)',
                style: CivicTheme.labelEn(size: 12, color: CivicTheme.textSecondary),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _metricDropdown(
                    value: _seriesAKey,
                    color: CivicTheme.civicBlue,
                    onChanged: (v) => setState(() => _seriesAKey = v),
                  ),
                  const SizedBox(width: 6),
                  _metricDropdown(
                    value: _seriesBKey,
                    color: CivicTheme.typeRRed,
                    onChanged: (v) => setState(() => _seriesBKey = v),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _chartPaused = !_chartPaused),
                    icon: Icon(
                      _chartPaused ? Icons.play_arrow : Icons.pause,
                      size: 18,
                    ),
                    label: Text(_chartPaused ? 'Resume' : 'Pause'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 210,
            child: spotsA.isEmpty && spotsB.isEmpty
                ? Center(
                    child: Text(
                      'Connect OBD2 or start Demo Mode to stream live telemetry graphs.',
                      style: CivicTheme.labelEn(
                        size: 13,
                        color: CivicTheme.textMuted,
                      ),
                    ),
                  )
                : RepaintBoundary(
                    child: LineChart(
                      LineChartData(
                        minY: 0,
                        maxY: 100,
                        minX: 0,
                        maxX: (ObdService.maxChartPoints - 1).toDouble(),
                        clipData: const FlClipData.all(),
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval: 25,
                          getDrawingHorizontalLine: (_) => const FlLine(
                            color: CivicTheme.cardBorder,
                            strokeWidth: 0.8,
                          ),
                        ),
                        borderData: FlBorderData(
                          show: true,
                          border: Border.all(color: CivicTheme.cardBorder),
                        ),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          bottomTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 42,
                              interval: 50,
                              getTitlesWidget: (val, _) {
                                final raw = metaA.chartMin +
                                    (val / 100.0) * (metaA.chartMax - metaA.chartMin);
                                return Text(
                                  raw.toStringAsFixed(0),
                                  style: CivicTheme.labelEn(
                                    size: 10,
                                    color: CivicTheme.civicBlue,
                                  ),
                                );
                              },
                            ),
                          ),
                          rightTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 42,
                              interval: 50,
                              getTitlesWidget: (val, _) {
                                final raw = metaB.chartMin +
                                    (val / 100.0) * (metaB.chartMax - metaB.chartMin);
                                return Text(
                                  raw.toStringAsFixed(0),
                                  style: CivicTheme.labelEn(
                                    size: 10,
                                    color: CivicTheme.typeRRed,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: spotsA,
                            isCurved: false,
                            color: CivicTheme.civicBlue,
                            barWidth: 2.2,
                            dotData: const FlDotData(show: false),
                          ),
                          LineChartBarData(
                            spots: spotsB,
                            isCurved: false,
                            color: CivicTheme.typeRRed,
                            barWidth: 2.2,
                            dotData: const FlDotData(show: false),
                          ),
                        ],
                      ),
                      duration: Duration.zero,
                    ),
                  ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _legendDot(CivicTheme.civicBlue, '${metaA.titleEn} (${metaA.unit})'),
              const SizedBox(width: 14),
              _legendDot(CivicTheme.typeRRed, '${metaB.titleEn} (${metaB.unit})'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricDropdown({
    required String value,
    required Color color,
    required ValueChanged<String> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: CivicTheme.bgObsidian,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          dropdownColor: CivicTheme.cardSlateElevated,
          style: CivicTheme.labelEn(size: 12, color: color),
          items: CivicSensorCatalog.chartMetricKeys.map((k) {
            final m = CivicSensorCatalog.byKey[k]!;
            return DropdownMenuItem(value: k, child: Text(m.titleEn));
          }).toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 3,
          color: color,
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: CivicTheme.labelEn(size: 11, color: CivicTheme.textSecondary),
        ),
      ],
    );
  }

  Widget _buildMode06Section() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CivicTheme.cardDecoration(),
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
                      'MODE \$06 — PRE-CEL ON-BOARD MONITORING',
                      style: CivicTheme.labelEn(
                        size: 12,
                        color: CivicTheme.civicBlue,
                      ),
                    ),
                    Text(
                      'نتائج الفحص الذاتي المسبق (قبل إضاءة لمبة الأعطال)',
                      textDirection: TextDirection.rtl,
                      style: CivicTheme.arabic(
                        size: 11.5,
                        color: CivicTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: _loadingMode06 ? null : _fetchMode06,
                icon: _loadingMode06
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('READ MODE 06'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_mode06.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: CivicTheme.cardDecoration(
                bgColor: CivicTheme.bgObsidian,
                radius: 10,
              ),
              child: Text(
                'Tap "READ MODE 06" while connected (or in Demo Mode) to inspect Catalyst, O2 Sensors, EGR, EVAP, and Cylinder Misfire counts.',
                style: CivicTheme.labelEn(
                  size: 12.5,
                  color: CivicTheme.textSecondary,
                ),
              ),
            )
          else
            ..._mode06.map((item) {
              final color = item.passed
                  ? CivicTheme.emeraldHealthy
                  : CivicTheme.typeRRed;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: CivicTheme.cardDecoration(
                  bgColor: CivicTheme.bgObsidian,
                  borderColor: color.withValues(alpha: 0.35),
                  radius: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${item.componentEn}  [${item.midHex}/${item.tidHex}]',
                            style: CivicTheme.telemetryNumber(size: 14.5),
                          ),
                          Text(
                            item.componentAr,
                            textDirection: TextDirection.rtl,
                            style: CivicTheme.arabic(
                              size: 11,
                              color: CivicTheme.textMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${item.testNameEn} • Range: ${item.minLimit.toStringAsFixed(2)} – ${item.maxLimit.toStringAsFixed(2)} ${item.unit}',
                            style: CivicTheme.labelEn(
                              size: 11,
                              color: CivicTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${item.value.toStringAsFixed(item.unit == 'cnt' ? 0 : 2)} ${item.unit}',
                          style: CivicTheme.telemetryNumber(
                            size: 17,
                            color: color,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.passed ? 'PASS' : 'WARN',
                            style: CivicTheme.labelEn(
                              size: 10,
                              color: color,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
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
