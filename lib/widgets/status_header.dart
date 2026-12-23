import 'package:material_ui/material_ui.dart';

import '../models/telemetry_data.dart';
import '../services/obd_service.dart';
import '../theme/civic_theme.dart';
import 'connection_help_dialog.dart';
import 'device_picker_sheet.dart';

/// Compact cockpit status bar with connection state, voltage, coolant badge,
/// device picker trigger, HUD toggle, and connection help icon.
class StatusHeader extends StatelessWidget {
  final ObdService obdService;
  final TelemetrySnapshot snapshot;
  final bool hudMode;
  final VoidCallback onToggleHud;

  const StatusHeader({
    super.key,
    required this.obdService,
    required this.snapshot,
    required this.hudMode,
    required this.onToggleHud,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ObdConnectionStateInfo>(
      valueListenable: obdService.connectionNotifier,
      builder: (context, conn, _) {
        final (statusText, statusColor) = switch (conn.mode) {
          ObdConnectionMode.classicSpp =>
            ('OBD2 CONNECTED', CivicTheme.emeraldHealthy),
          ObdConnectionMode.ble =>
            ('OBD2 BLE CONNECTED', CivicTheme.emeraldHealthy),
          ObdConnectionMode.demo => ('DEMO MODE', CivicTheme.amberWarn),
          ObdConnectionMode.connecting => ('CONNECTING...', CivicTheme.civicBlue),
          ObdConnectionMode.disconnected => ('DISCONNECTED', CivicTheme.typeRRed),
        };

        final coolant = snapshot.coolantC;
        final coolantColor = coolant == null
            ? CivicTheme.textMuted
            : coolant > 98
                ? CivicTheme.typeRRed
                : coolant > 95
                    ? CivicTheme.amberWarn
                    : CivicTheme.civicBlue;

        final volt = snapshot.voltageV;
        final voltColor = volt == null
            ? CivicTheme.textMuted
            : (volt < 12.2 && (snapshot.rpm ?? 0) > 450)
                ? CivicTheme.typeRRed
                : CivicTheme.emeraldHealthy;

        final statusPill = Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => DevicePickerSheet.show(context, obdService),
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: statusColor.withValues(alpha: 0.6),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 8, color: statusColor),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      statusText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CivicTheme.labelEn(
                        size: 11.5,
                        color: statusColor,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        final voltBadge = _MiniBadge(
          icon: Icons.battery_charging_full,
          text: volt == null ? '--V' : '${volt.toStringAsFixed(1)}V',
          color: voltColor,
        );
        final coolantBadge = _MiniBadge(
          icon: Icons.thermostat,
          text: coolant == null ? '--°C' : '${coolant.toStringAsFixed(0)}°C',
          color: coolantColor,
        );
        final hudBtn = SizedBox(
          width: 44,
          height: 44,
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: 'HUD Mirror Mode',
            onPressed: onToggleHud,
            icon: Icon(
              Icons.flip,
              color: hudMode ? CivicTheme.typeRRed : CivicTheme.civicBlue,
              size: 21,
            ),
          ),
        );
        final helpBtn = SizedBox(
          width: 44,
          height: 44,
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: 'Connection Help Guide',
            onPressed: () => ConnectionHelpDialog.show(context),
            icon: const Icon(
              Icons.help_outline,
              color: CivicTheme.textSecondary,
              size: 21,
            ),
          ),
        );

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: CivicTheme.cardDecoration(
            bgColor: hudMode ? Colors.black : CivicTheme.cardSlate,
            borderColor: CivicTheme.cardBorder,
            radius: 12,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 520) {
                return Row(
                  children: [
                    if (!hudMode) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: Image.asset(
                          'assets/images/civic_emblem.png',
                          width: 30,
                          height: 30,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'MY HONDA',
                        style: CivicTheme.gaugeOrbitron(
                          size: 11.5,
                          color: CivicTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Flexible(child: statusPill),
                    const SizedBox(width: 8),
                    voltBadge,
                    const SizedBox(width: 6),
                    coolantBadge,
                    const Spacer(),
                    hudBtn,
                    helpBtn,
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(child: statusPill),
                      const SizedBox(width: 4),
                      hudBtn,
                      helpBtn,
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      voltBadge,
                      const SizedBox(width: 6),
                      coolantBadge,
                    ],
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _MiniBadge extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _MiniBadge({
    required this.icon,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 3),
          Text(
            text,
            style: CivicTheme.telemetryNumber(size: 13.5, color: color),
          ),
        ],
      ),
    );
  }
}
