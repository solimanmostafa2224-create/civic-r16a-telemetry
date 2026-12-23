import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/telemetry_data.dart';
import '../services/alert_service.dart';
import '../services/obd_service.dart';
import '../services/storage_service.dart';
import '../theme/civic_theme.dart';
import 'dashboard_screen.dart';
import 'diagnostics_screen.dart';
import 'health_charts_screen.dart';
import 'maintenance_screen.dart';
import 'settings_screen.dart';

/// Main responsive automotive shell:
/// - Landscape car head unit: NavigationRail (left) + 5 tabs
/// - Portrait smartphone: NavigationBar (bottom) + 5 tabs
/// Manages WakelockPlus automatically when on Dashboard or HUD mode.
class HomeShell extends StatefulWidget {
  final ObdService obdService;
  final StorageService storage;
  final AlertService alertService;

  const HomeShell({
    super.key,
    required this.obdService,
    required this.storage,
    required this.alertService,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;
  bool _hudMode = false;
  StreamSubscription<TelemetrySnapshot>? _alertSub;

  @override
  void initState() {
    super.initState();
    widget.alertService.voiceEnabled = widget.storage.voiceAlertsEnabled;
    _alertSub = widget.obdService.telemetryStream.listen(
      widget.alertService.evaluateTelemetry,
    );
    _syncWakelock();
  }

  void _syncWakelock() {
    final keepAwake = _selectedIndex == 0 || _hudMode;
    try {
      if (keepAwake) {
        WakelockPlus.enable();
      } else {
        WakelockPlus.disable();
      }
    } catch (_) {
      // Safe no-op in widget tests / unsupported environments.
    }
  }

  void _selectTab(int idx) {
    if (idx == _selectedIndex) return;
    setState(() {
      _selectedIndex = idx;
      if (idx != 0) _hudMode = false;
    });
    _syncWakelock();
  }

  void _toggleHud() {
    setState(() => _hudMode = !_hudMode);
    _syncWakelock();
  }

  @override
  void dispose() {
    _alertSub?.cancel();
    try {
      WakelockPlus.disable();
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width >= size.height && size.width >= 680;

    final body = Stack(
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: child,
          ),
          child: KeyedSubtree(
            key: ValueKey(_selectedIndex),
            child: _buildActiveScreen(),
          ),
        ),
        // Floating dismissible safety alert banner
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: ValueListenableBuilder<ActiveAlert?>(
            valueListenable: widget.alertService.activeAlertNotifier,
            builder: (context, alert, _) {
              if (alert == null || _hudMode) return const SizedBox.shrink();
              final color = alert.severity == HealthSeverity.critical
                  ? CivicTheme.typeRRed
                  : CivicTheme.amberWarn;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: CivicTheme.cardDecoration(
                  bgColor: const Color(0xFF1A1014),
                  borderColor: color,
                  radius: 12,
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: color, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            alert.messageEn,
                            style: CivicTheme.telemetryNumber(
                              size: 14,
                              color: color,
                            ),
                          ),
                          Text(
                            alert.messageAr,
                            textDirection: TextDirection.rtl,
                            style: CivicTheme.arabic(
                              size: 12,
                              color: CivicTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: widget.alertService.dismissBanner,
                      icon: const Icon(Icons.close, color: CivicTheme.textSecondary),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );

    if (isLandscape) {
      return Scaffold(
        body: Row(
          children: [
            if (!_hudMode)
              NavigationRail(
                selectedIndex: _selectedIndex,
                onDestinationSelected: _selectTab,
                labelType: NavigationRailLabelType.all,
                minWidth: 74,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.speed,
                        color: CivicTheme.typeRRed,
                        size: 26,
                      ),
                      Text(
                        'R16A',
                        style: CivicTheme.gaugeOrbitron(
                          size: 10,
                          color: CivicTheme.civicBlue,
                        ),
                      ),
                    ],
                  ),
                ),
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    selectedIcon: Icon(Icons.dashboard),
                    label: Text('Dash'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.monitor_heart_outlined),
                    selectedIcon: Icon(Icons.monitor_heart),
                    label: Text('Health'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.troubleshoot_outlined),
                    selectedIcon: Icon(Icons.troubleshoot),
                    label: Text('Diag'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.build_outlined),
                    selectedIcon: Icon(Icons.build),
                    label: Text('Maint'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.timer_outlined),
                    selectedIcon: Icon(Icons.timer),
                    label: Text('Perf'),
                  ),
                ],
              ),
            if (!_hudMode) const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      body: body,
      bottomNavigationBar: _hudMode
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: _selectTab,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard),
                  label: 'Dashboard',
                ),
                NavigationDestination(
                  icon: Icon(Icons.monitor_heart_outlined),
                  selectedIcon: Icon(Icons.monitor_heart),
                  label: 'Health',
                ),
                NavigationDestination(
                  icon: Icon(Icons.troubleshoot_outlined),
                  selectedIcon: Icon(Icons.troubleshoot),
                  label: 'Diag',
                ),
                NavigationDestination(
                  icon: Icon(Icons.build_outlined),
                  selectedIcon: Icon(Icons.build),
                  label: 'Maint',
                ),
                NavigationDestination(
                  icon: Icon(Icons.timer_outlined),
                  selectedIcon: Icon(Icons.timer),
                  label: 'Perf',
                ),
              ],
            ),
    );
  }

  Widget _buildActiveScreen() {
    switch (_selectedIndex) {
      case 0:
        return DashboardScreen(
          obdService: widget.obdService,
          hudMode: _hudMode,
          onToggleHud: _toggleHud,
        );
      case 1:
        return HealthChartsScreen(
          obdService: widget.obdService,
          isActive: _selectedIndex == 1,
        );
      case 2:
        return DiagnosticsScreen(
          obdService: widget.obdService,
          storage: widget.storage,
          alertService: widget.alertService,
        );
      case 3:
        return MaintenanceScreen(
          obdService: widget.obdService,
          storage: widget.storage,
        );
      case 4:
      default:
        return SettingsScreen(
          obdService: widget.obdService,
          storage: widget.storage,
          alertService: widget.alertService,
        );
    }
  }
}
