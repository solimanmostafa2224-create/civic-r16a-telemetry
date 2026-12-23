import 'package:material_ui/material_ui.dart';

import '../models/telemetry_data.dart';
import '../services/obd_service.dart';
import '../theme/civic_theme.dart';
import '../widgets/radial_gauges.dart';
import '../widgets/status_header.dart';
import '../widgets/telemetry_card.dart';

/// Live Telemetry Dashboard & HUD Mirror Screen.
class DashboardScreen extends StatelessWidget {
  final ObdService obdService;
  final bool hudMode;
  final VoidCallback onToggleHud;

  const DashboardScreen({
    super.key,
    required this.obdService,
    required this.hudMode,
    required this.onToggleHud,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TelemetrySnapshot>(
      valueListenable: obdService.telemetryNotifier,
      builder: (context, snap, _) {
        return ValueListenableBuilder<Set<int>>(
          valueListenable: obdService.supportedPidsNotifier,
          builder: (context, _, _) {
            final content = _buildBody(context, snap);
            if (!hudMode) return content;
            return Container(
              color: Colors.black,
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.diagonal3Values(-1, 1, 1),
                child: content,
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, TelemetrySnapshot snap) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width >= size.height && size.width >= 680;
    final gaugeSize = isLandscape
        ? (size.height * 0.42).clamp(155.0, 225.0)
        : (size.width * 0.43).clamp(145.0, 195.0);

    final cards = _buildSupportedCards(snap);

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StatusHeader(
              obdService: obdService,
              snapshot: snap,
              hudMode: hudMode,
              onToggleHud: onToggleHud,
            ),
            const SizedBox(height: 10),
            if (isLandscape)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    flex: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                      decoration: CivicTheme.cardDecoration(
                        bgColor: hudMode ? Colors.black : CivicTheme.cardSlate,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Flexible(
                            child: RpmGaugeWidget(
                              rpm: snap.rpm ?? 0,
                              size: gaugeSize,
                              hudMode: hudMode,
                            ),
                          ),
                          Flexible(
                            child: CoolantGaugeWidget(
                              tempC: snap.coolantC,
                              size: gaugeSize,
                              hudMode: hudMode,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 5,
                    child: _buildCardsGrid(cards, crossAxisCount: 2),
                  ),
                ],
              )
            else ...[
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                decoration: CivicTheme.cardDecoration(
                  bgColor: hudMode ? Colors.black : CivicTheme.cardSlate,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Flexible(
                      child: RpmGaugeWidget(
                        rpm: snap.rpm ?? 0,
                        size: gaugeSize,
                        hudMode: hudMode,
                      ),
                    ),
                    Flexible(
                      child: CoolantGaugeWidget(
                        tempC: snap.coolantC,
                        size: gaugeSize,
                        hudMode: hudMode,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _buildCardsGrid(cards, crossAxisCount: 2),
            ],
            if (isLandscape && cards.length > 6) ...[
              const SizedBox(height: 10),
              _buildCardsGrid(cards.skip(6).toList(), crossAxisCount: 4),
            ],
            if (!obdService.connectionNotifier.value.isConnected && !hudMode) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: CivicTheme.cardDecoration(
                  borderColor: CivicTheme.civicBlue.withValues(alpha: 0.4),
                  bgColor: CivicTheme.civicBlue.withValues(alpha: 0.06),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, color: CivicTheme.civicBlue),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Tap the DISCONNECTED pill above to connect your ELM327 / Vgate iCar2 or start Demo Mode.',
                        style: CivicTheme.labelEn(
                          size: 13,
                          color: CivicTheme.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () => obdService.startDemoMode(),
                      child: const Text('DEMO'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCardsGrid(List<Widget> cards, {required int crossAxisCount}) {
    if (cards.isEmpty) return const SizedBox.shrink();
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: cards.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        mainAxisExtent: 86,
      ),
      itemBuilder: (_, index) => cards[index],
    );
  }

  List<Widget> _buildSupportedCards(TelemetrySnapshot snap) {
    final list = <Widget>[];
    final stats = obdService.sessionStats;

    if (obdService.isPidSupported(0x0D)) {
      list.add(
        TelemetryCard(
          sensorKey: 'speed',
          valueText: snap.speedKmh?.toStringAsFixed(0) ?? '--',
          valueColor: hudMode ? CivicTheme.civicBlue : CivicTheme.textPrimary,
          stat: stats['speed'],
          onResetStat: obdService.resetSessionStats,
          hudMode: hudMode,
        ),
      );
    }

    if (obdService.isPidSupported(0x04)) {
      list.add(
        TelemetryCard(
          sensorKey: 'load',
          valueText: snap.engineLoadPct?.toStringAsFixed(0) ?? '--',
          valueColor: (snap.engineLoadPct ?? 0) > 85
              ? CivicTheme.typeRRed
              : CivicTheme.civicBlue,
          stat: stats['load'],
          onResetStat: obdService.resetSessionStats,
          hudMode: hudMode,
        ),
      );
    }

    if (obdService.isPidSupported(0x0F)) {
      list.add(
        TelemetryCard(
          sensorKey: 'iat',
          valueText: snap.iatC?.toStringAsFixed(0) ?? '--',
          valueColor: (snap.iatC ?? 0) > 55
              ? CivicTheme.amberWarn
              : CivicTheme.civicBlue,
          stat: stats['iat'],
          onResetStat: obdService.resetSessionStats,
          hudMode: hudMode,
        ),
      );
    }

    if (obdService.isPidSupported(0x11)) {
      list.add(
        TelemetryCard(
          sensorKey: 'throttle',
          valueText: snap.throttlePct?.toStringAsFixed(1) ?? '--',
          valueColor: CivicTheme.civicBlue,
          stat: stats['throttle'],
          onResetStat: obdService.resetSessionStats,
          hudMode: hudMode,
        ),
      );
    }

    if (obdService.isPidSupported(0x10) || obdService.isPidSupported(0x0B)) {
      final l100 = snap.fuelLPer100Km;
      final kmpl = snap.fuelKmPerL;
      list.add(
        TelemetryCard(
          sensorKey: 'fuel',
          valueText: l100 != null ? l100.toStringAsFixed(1) : '--',
          secondaryText: kmpl != null ? '${kmpl.toStringAsFixed(1)} km/L' : null,
          valueColor: CivicTheme.emeraldHealthy,
          stat: stats['fuel'],
          onResetStat: obdService.resetSessionStats,
          hudMode: hudMode,
        ),
      );
    }

    if (obdService.isPidSupported(0x07)) {
      final ltft = snap.ltftPct;
      final ltftColor = ltft == null
          ? CivicTheme.textMuted
          : ltft.abs() > 12
              ? CivicTheme.typeRRed
              : ltft.abs() > 7
                  ? CivicTheme.amberWarn
                  : CivicTheme.emeraldHealthy;
      list.add(
        TelemetryCard(
          sensorKey: 'ltft',
          valueText: ltft == null
              ? '--'
              : '${ltft >= 0 ? '+' : ''}${ltft.toStringAsFixed(1)}',
          valueColor: ltftColor,
          accentBorderColor:
              (ltft != null && ltft.abs() > 12) ? CivicTheme.typeRRed : null,
          stat: stats['ltft'],
          onResetStat: obdService.resetSessionStats,
          hudMode: hudMode,
        ),
      );
    }

    if (!hudMode) {
      if (obdService.isPidSupported(0x06)) {
        final stft = snap.stftPct;
        list.add(
          TelemetryCard(
            sensorKey: 'stft',
            valueText: stft == null
                ? '--'
                : '${stft >= 0 ? '+' : ''}${stft.toStringAsFixed(1)}',
            valueColor: CivicTheme.civicBlue,
            stat: stats['stft'],
            onResetStat: obdService.resetSessionStats,
          ),
        );
      }

      if (obdService.isPidSupported(0x0E)) {
        list.add(
          TelemetryCard(
            sensorKey: 'timing',
            valueText: snap.timingAdvanceDeg?.toStringAsFixed(1) ?? '--',
            valueColor: CivicTheme.textPrimary,
            stat: stats['timing'],
            onResetStat: obdService.resetSessionStats,
          ),
        );
      }

      if (obdService.isPidSupported(0x14)) {
        list.add(
          TelemetryCard(
            sensorKey: 'o2s1',
            valueText: snap.o2B1S1V?.toStringAsFixed(2) ?? '--',
            valueColor: CivicTheme.civicBlue,
            stat: stats['o2s1'],
            onResetStat: obdService.resetSessionStats,
          ),
        );
      }

      if (obdService.isPidSupported(0x15)) {
        list.add(
          TelemetryCard(
            sensorKey: 'o2s2',
            valueText: snap.o2B1S2V?.toStringAsFixed(2) ?? '--',
            valueColor: CivicTheme.emeraldHealthy,
            stat: stats['o2s2'],
            onResetStat: obdService.resetSessionStats,
          ),
        );
      }

      if (obdService.isPidSupported(0x1F)) {
        final mins = snap.runTimeSec == null ? null : (snap.runTimeSec! / 60.0);
        list.add(
          TelemetryCard(
            sensorKey: 'runtime',
            valueText: mins?.toStringAsFixed(1) ?? '--',
            valueColor: CivicTheme.textPrimary,
            stat: stats['runtime'],
            onResetStat: obdService.resetSessionStats,
          ),
        );
      }

      if (obdService.isPidSupported(0x21)) {
        list.add(
          TelemetryCard(
            sensorKey: 'milDist',
            valueText: snap.milDistanceKm?.toString() ?? '--',
            valueColor: (snap.milDistanceKm ?? 0) > 0
                ? CivicTheme.typeRRed
                : CivicTheme.emeraldHealthy,
            stat: stats['milDist'],
            onResetStat: obdService.resetSessionStats,
          ),
        );
      }

      if (obdService.isPidSupported(0x31)) {
        list.add(
          TelemetryCard(
            sensorKey: 'clearDist',
            valueText: snap.sinceClearDistanceKm?.toString() ?? '--',
            valueColor: CivicTheme.textPrimary,
            stat: stats['clearDist'],
            onResetStat: obdService.resetSessionStats,
          ),
        );
      }
    }

    return list;
  }
}
