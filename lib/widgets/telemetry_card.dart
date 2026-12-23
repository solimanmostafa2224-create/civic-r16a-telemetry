import 'package:material_ui/material_ui.dart';

import '../data/sensor_metadata.dart';
import '../models/telemetry_data.dart';
import '../theme/civic_theme.dart';

/// Tappable digital telemetry card showing live reading + Arabic subtitle.
/// Tapping opens a compact modal showing session Min / Avg / Max + Arabic normal range guide.
class TelemetryCard extends StatelessWidget {
  final String sensorKey;
  final String valueText;
  final String? secondaryText;
  final Color valueColor;
  final Color? accentBorderColor;
  final SensorStat? stat;
  final VoidCallback? onResetStat;
  final bool hudMode;

  const TelemetryCard({
    super.key,
    required this.sensorKey,
    required this.valueText,
    this.secondaryText,
    this.valueColor = CivicTheme.civicBlue,
    this.accentBorderColor,
    this.stat,
    this.onResetStat,
    this.hudMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final meta = CivicSensorCatalog.byKey[sensorKey];
    final titleEn = meta?.titleEn ?? sensorKey.toUpperCase();
    final titleAr = meta?.titleAr ?? '';
    final unit = meta?.unit ?? '';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: meta == null
            ? null
            : () => _showSensorDetailsSheet(context, meta, stat),
        child: Container(
          constraints: const BoxConstraints(minHeight: 82),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: CivicTheme.cardDecoration(
            bgColor: hudMode ? Colors.black : CivicTheme.cardSlate,
            borderColor: accentBorderColor ?? CivicTheme.cardBorder,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      titleEn.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CivicTheme.labelEn(
                        size: 11,
                        color: CivicTheme.textSecondary,
                      ),
                    ),
                  ),
                  if (unit.isNotEmpty)
                    Text(
                      unit,
                      style: CivicTheme.labelEn(
                        size: 10,
                        color: CivicTheme.textMuted,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: Text(
                      valueText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hudMode
                          ? CivicTheme.gaugeOrbitron(
                              size: 22,
                              color: valueColor,
                            )
                          : CivicTheme.telemetryNumber(
                              size: 26,
                              color: valueColor,
                            ),
                    ),
                  ),
                  if (secondaryText != null) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        secondaryText!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: CivicTheme.labelEn(
                          size: 12,
                          color: CivicTheme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (!hudMode && titleAr.isNotEmpty)
                Text(
                  titleAr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.rtl,
                  style: CivicTheme.arabic(
                    size: 10.5,
                    color: CivicTheme.textMuted,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSensorDetailsSheet(
    BuildContext context,
    SensorMetadata meta,
    SensorStat? stat,
  ) {
    String fmt(double? v) {
      if (v == null) return '--';
      if (meta.key == 'o2s1' || meta.key == 'o2s2') {
        return v.toStringAsFixed(2);
      }
      if (meta.key == 'rpm' ||
          meta.key == 'speed' ||
          meta.key == 'milDist' ||
          meta.key == 'clearDist') {
        return v.toStringAsFixed(0);
      }
      return v.toStringAsFixed(1);
    }

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            meta.titleEn,
                            style: CivicTheme.telemetryNumber(
                              size: 20,
                              color: CivicTheme.civicBlue,
                            ),
                          ),
                          Text(
                            meta.titleAr,
                            textDirection: TextDirection.rtl,
                            style: CivicTheme.arabic(
                              size: 14,
                              color: CivicTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close, color: CivicTheme.textSecondary),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _StatPill(label: 'MIN', value: fmt(stat?.min), unit: meta.unit),
                    const SizedBox(width: 8),
                    _StatPill(
                      label: 'AVG',
                      value: fmt(stat?.avg),
                      unit: meta.unit,
                      color: CivicTheme.civicBlue,
                    ),
                    const SizedBox(width: 8),
                    _StatPill(
                      label: 'MAX',
                      value: fmt(stat?.max),
                      unit: meta.unit,
                      color: CivicTheme.typeRRedAccent,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: CivicTheme.cardDecoration(
                    bgColor: CivicTheme.bgObsidian,
                    radius: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'Normal Range (R16A): ${meta.normalRange}',
                        textAlign: TextAlign.right,
                        style: CivicTheme.labelEn(
                          size: 12,
                          color: CivicTheme.emeraldHealthy,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        meta.explanationAr,
                        textDirection: TextDirection.rtl,
                        textAlign: TextAlign.right,
                        style: CivicTheme.arabic(
                          size: 13,
                          color: CivicTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onResetStat != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      onResetStat!();
                      Navigator.pop(ctx);
                    },
                    icon: const Icon(Icons.restart_alt, size: 18),
                    label: const Text('Reset Session Stats'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StatPill extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final Color color;

  const _StatPill({
    required this.label,
    required this.value,
    required this.unit,
    this.color = CivicTheme.textPrimary,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: CivicTheme.cardDecoration(
          bgColor: CivicTheme.bgObsidian,
          radius: 10,
        ),
        child: Column(
          children: [
            Text(
              label,
              style: CivicTheme.labelEn(size: 11, color: CivicTheme.textSecondary),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: CivicTheme.telemetryNumber(size: 20, color: color),
            ),
            Text(
              unit,
              style: CivicTheme.labelEn(size: 10, color: CivicTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
