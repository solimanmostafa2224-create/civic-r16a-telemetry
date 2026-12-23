import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/maintenance_models.dart';
import '../models/telemetry_data.dart';
import '../services/alert_service.dart';
import '../services/backup_service.dart';
import '../services/obd_service.dart';
import '../services/storage_service.dart';
import '../theme/civic_theme.dart';

enum _TimerPhase { idle, armed, running, finished }

/// 0–100 km/h Performance Timer, Local JSON Backup/Restore (NO Cloud / NO Sign-In),
/// and audio/safety settings.
class SettingsScreen extends StatefulWidget {
  final ObdService obdService;
  final StorageService storage;
  final AlertService alertService;

  const SettingsScreen({
    super.key,
    required this.obdService,
    required this.storage,
    required this.alertService,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final BackupService _backupService = BackupService(widget.storage);

  // 0–100 km/h timer
  _TimerPhase _phase = _TimerPhase.idle;
  final Stopwatch _stopwatch = Stopwatch();
  Timer? _uiTick;
  StreamSubscription<TelemetrySnapshot>? _speedSub;
  double _lastSeconds = 0;

  // Backup status
  bool _backupBusy = false;
  BackupResult? _lastBackupResult;

  @override
  void initState() {
    super.initState();
    _speedSub = widget.obdService.telemetryStream.listen(_onSpeedSample);
  }

  void _armTimer() {
    _stopwatch
      ..stop()
      ..reset();
    _uiTick?.cancel();
    setState(() {
      _phase = _TimerPhase.armed;
      _lastSeconds = 0;
    });
  }

  void _cancelTimer() {
    _stopwatch.stop();
    _uiTick?.cancel();
    setState(() => _phase = _TimerPhase.idle);
  }

  void _onSpeedSample(TelemetrySnapshot snap) {
    final speed = snap.speedKmh ?? 0;
    if (_phase == _TimerPhase.armed && speed > 0) {
      _stopwatch
        ..reset()
        ..start();
      _uiTick?.cancel();
      _uiTick = Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (!mounted || _phase != _TimerPhase.running) return;
        setState(() => _lastSeconds = _stopwatch.elapsedMilliseconds / 1000.0);
      });
      setState(() => _phase = _TimerPhase.running);
    } else if (_phase == _TimerPhase.running && speed >= 100.0) {
      _stopwatch.stop();
      _uiTick?.cancel();
      final elapsed = _stopwatch.elapsedMilliseconds / 1000.0;
      final isDemo =
          widget.obdService.connectionNotifier.value.mode == ObdConnectionMode.demo;
      widget.storage.addAccelerationRun(
        AccelerationRun(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          seconds: elapsed,
          recordedAt: DateTime.now(),
          isDemo: isDemo,
        ),
      );
      setState(() {
        _lastSeconds = elapsed;
        _phase = _TimerPhase.finished;
      });
    }
  }

  Future<void> _exportBackup() async {
    setState(() => _backupBusy = true);
    final res = await _backupService.exportLocalBackup();
    if (!mounted) return;
    setState(() {
      _backupBusy = false;
      _lastBackupResult = res;
    });
  }

  Future<void> _importBackup() async {
    setState(() => _backupBusy = true);
    final res = await _backupService.importLocalBackup();
    if (!mounted) return;
    setState(() {
      _backupBusy = false;
      _lastBackupResult = res;
    });
  }

  @override
  void dispose() {
    _speedSub?.cancel();
    _uiTick?.cancel();
    _stopwatch.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.storage.dataVersion,
      builder: (context, _, _) {
        final runs = widget.storage.bestRuns;
        final isDemo = widget.obdService.connectionNotifier.value.mode ==
            ObdConnectionMode.demo;
        final phaseColor = switch (_phase) {
          _TimerPhase.idle => CivicTheme.textSecondary,
          _TimerPhase.armed => CivicTheme.amberWarn,
          _TimerPhase.running => CivicTheme.civicBlue,
          _TimerPhase.finished => CivicTheme.emeraldHealthy,
        };
        final phaseLabel = switch (_phase) {
          _TimerPhase.idle => 'READY — STOP AT 0 KM/H & TAP ARM',
          _TimerPhase.armed => 'ARMED — LAUNCH WHEN SPEED > 0',
          _TimerPhase.running => 'TIMING... REACH 100 KM/H',
          _TimerPhase.finished => 'RUN COMPLETE — SAVED',
        };

        return SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // My Honda Branding Header Card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: CivicTheme.cardDecoration(
                    borderColor: CivicTheme.typeRRed.withValues(alpha: 0.4),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.asset(
                          'assets/images/civic_emblem.png',
                          width: 64,
                          height: 64,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'My Honda',
                              style: CivicTheme.gaugeOrbitron(
                                size: 22,
                                color: CivicTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '2009/2010 Civic 1.6L R16A • Strictly Read-Only',
                              style: CivicTheme.labelEn(
                                size: 12,
                                color: CivicTheme.civicBlue,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: CivicTheme.typeRRed.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: CivicTheme.typeRRed.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Text(
                          'v1.0.3',
                          style: CivicTheme.labelEn(
                            size: 11.5,
                            color: CivicTheme.typeRRed,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 0-100 km/h Timer Card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: CivicTheme.cardDecoration(
                    borderColor: phaseColor.withValues(alpha: 0.5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '0 – 100 KM/H PERFORMANCE TIMER',
                        style: CivicTheme.labelEn(
                          size: 12,
                          color: CivicTheme.typeRRedAccent,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: Text(
                          '${_lastSeconds.toStringAsFixed(2)} s',
                          style: CivicTheme.gaugeOrbitron(
                            size: 38,
                            color: phaseColor,
                          ),
                        ),
                      ),
                      Center(
                        child: Text(
                          phaseLabel,
                          style: CivicTheme.labelEn(
                            size: 12,
                            color: phaseColor,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: CivicTheme.typeRRed,
                            ),
                            onPressed: _armTimer,
                            icon: const Icon(Icons.timer_outlined, size: 18),
                            label: const Text('ARM 0–100 TIMER'),
                          ),
                          if (_phase == _TimerPhase.armed ||
                              _phase == _TimerPhase.running)
                            OutlinedButton(
                              onPressed: _cancelTimer,
                              child: const Text('CANCEL'),
                            ),
                          if (isDemo)
                            OutlinedButton.icon(
                              onPressed: () {
                                _armTimer();
                                widget.obdService.triggerDemoSprint();
                              },
                              icon: const Icon(Icons.speed, size: 18),
                              label: const Text('SIMULATE SPRINT'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (runs.isNotEmpty) ...[
                        Text(
                          'PERSONAL BEST RECORDS',
                          style: CivicTheme.labelEn(
                            size: 11,
                            color: CivicTheme.textMuted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...runs.take(5).toList().asMap().entries.map((entry) {
                          final idx = entry.key + 1;
                          final r = entry.value;
                          final date =
                              '${r.recordedAt.year}-${r.recordedAt.month.toString().padLeft(2, '0')}-${r.recordedAt.day.toString().padLeft(2, '0')}';
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '#$idx  ${r.seconds.toStringAsFixed(2)} s${r.isDemo ? ' (Demo)' : ''}',
                                  style: CivicTheme.telemetryNumber(
                                    size: 15,
                                    color: idx == 1
                                        ? CivicTheme.emeraldHealthy
                                        : CivicTheme.textPrimary,
                                  ),
                                ),
                                Text(
                                  date,
                                  style: CivicTheme.labelEn(
                                    size: 11,
                                    color: CivicTheme.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Local File Backup & Restore (NO Cloud / NO Google Sign-In)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: CivicTheme.cardDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'LOCAL FILE BACKUP & RESTORE (OFFLINE ONLY)',
                        style: CivicTheme.labelEn(
                          size: 12,
                          color: CivicTheme.civicBlue,
                        ),
                      ),
                      Text(
                        'حفظ واستعادة بيانات الصيانة والأعطال والرحلات محلياً بدون إنترنت أو حساب جوجل (civic_backup.json).',
                        textDirection: TextDirection.rtl,
                        style: CivicTheme.arabic(
                          size: 12,
                          color: CivicTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          ElevatedButton.icon(
                            onPressed: _backupBusy ? null : _exportBackup,
                            icon: const Icon(Icons.save_alt, size: 18),
                            label: Text(
                              'حفظ نسخة احتياطية على الهاتف',
                              style: CivicTheme.arabic(
                                size: 13,
                                color: CivicTheme.textPrimary,
                                weight: FontWeight.w700,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _backupBusy ? null : _importBackup,
                            icon: const Icon(Icons.restore_page_outlined, size: 18),
                            label: Text(
                              'استعادة نسخة احتياطية',
                              style: CivicTheme.arabic(
                                size: 13,
                                color: CivicTheme.civicBlue,
                                weight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_lastBackupResult != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: CivicTheme.cardDecoration(
                            bgColor: (_lastBackupResult!.success
                                    ? CivicTheme.emeraldHealthy
                                    : CivicTheme.amberWarn)
                                .withValues(alpha: 0.1),
                            borderColor: (_lastBackupResult!.success
                                    ? CivicTheme.emeraldHealthy
                                    : CivicTheme.amberWarn)
                                .withValues(alpha: 0.5),
                            radius: 8,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                _lastBackupResult!.messageAr,
                                textDirection: TextDirection.rtl,
                                style: CivicTheme.arabic(
                                  size: 12,
                                  color: _lastBackupResult!.success
                                      ? CivicTheme.emeraldHealthy
                                      : CivicTheme.amberWarn,
                                ),
                              ),
                              if (_lastBackupResult!.path != null)
                                Text(
                                  _lastBackupResult!.path!,
                                  style: CivicTheme.labelEn(
                                    size: 10.5,
                                    color: CivicTheme.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // OBD2 Protocol Selector (Civic R16A var.2)
                ValueListenableBuilder<ObdProtocolPreference>(
                  valueListenable: widget.obdService.protocolPreferenceNotifier,
                  builder: (context, selectedPref, _) {
                    return ValueListenableBuilder<ObdConnectionStateInfo>(
                      valueListenable: widget.obdService.connectionNotifier,
                      builder: (context, conn, _) {
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: CivicTheme.cardDecoration(
                            borderColor: CivicTheme.civicBlue.withValues(alpha: 0.4),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'OBD2 PROTOCOL (CIVIC R16A CAN)',
                                style: CivicTheme.labelEn(
                                  size: 12,
                                  color: CivicTheme.civicBlue,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'ضبط بروتوكول Civic var.2 للاتصال المستقر مع Vgate iCar2 BT3.0 (V-LINK).',
                                textDirection: TextDirection.rtl,
                                style: CivicTheme.arabic(
                                  size: 12,
                                  color: CivicTheme.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: ObdProtocolPreference.values.map((pref) {
                                  final active = selectedPref == pref;
                                  return SizedBox(
                                    height: 48,
                                    child: ChoiceChip(
                                      selected: active,
                                      selectedColor:
                                          CivicTheme.civicBlue.withValues(alpha: 0.22),
                                      backgroundColor: CivicTheme.bgObsidian,
                                      side: BorderSide(
                                        color: active
                                            ? CivicTheme.civicBlue
                                            : CivicTheme.cardBorder,
                                        width: active ? 1.4 : 1.0,
                                      ),
                                      label: Text(
                                        pref.shortLabel,
                                        style: CivicTheme.telemetryNumber(
                                          size: 14,
                                          color: active
                                              ? CivicTheme.civicBlue
                                              : CivicTheme.textSecondary,
                                        ),
                                      ),
                                      onSelected: (isSelected) {
                                        if (!isSelected) return;
                                        widget.storage.obdProtocolPreference = pref;
                                        widget.obdService.setProtocolPreference(pref);
                                        if (conn.isRealHardware) {
                                          widget.obdService.reinitializeProtocol();
                                        }
                                      },
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Selected: ${selectedPref.displayLabel}'
                                '${conn.protocol.isNotEmpty ? '  •  Active: ${conn.protocol}' : ''}',
                                style: CivicTheme.labelEn(
                                  size: 11.5,
                                  color: CivicTheme.textMuted,
                                ),
                              ),
                              const SizedBox(height: 12),
                              const Divider(),
                              const SizedBox(height: 10),
                              ValueListenableBuilder<ObdTimingMode>(
                                valueListenable: widget.obdService.timingModeNotifier,
                                builder: (context, timingMode, _) {
                                  return ValueListenableBuilder<bool>(
                                    valueListenable:
                                        widget.obdService.multiPidActiveNotifier,
                                    builder: (context, multiPid, _) {
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Text(
                                            'FAST MODE / ATST RESPONSE TIMEOUT',
                                            style: CivicTheme.labelEn(
                                              size: 11.5,
                                              color: CivicTheme.emeraldHealthy,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            children: ObdTimingMode.values
                                                .map((mode) {
                                              final isSel = timingMode == mode;
                                              return SizedBox(
                                                height: 48,
                                                child: ChoiceChip(
                                                  selected: isSel,
                                                  selectedColor: CivicTheme
                                                      .emeraldHealthy
                                                      .withValues(alpha: 0.2),
                                                  backgroundColor:
                                                      CivicTheme.bgObsidian,
                                                  side: BorderSide(
                                                    color: isSel
                                                        ? CivicTheme
                                                            .emeraldHealthy
                                                        : CivicTheme.cardBorder,
                                                    width: isSel ? 1.4 : 1.0,
                                                  ),
                                                  label: Text(
                                                    mode.label,
                                                    style: CivicTheme
                                                        .telemetryNumber(
                                                      size: 13.5,
                                                      color: isSel
                                                          ? CivicTheme
                                                              .emeraldHealthy
                                                          : CivicTheme
                                                              .textSecondary,
                                                    ),
                                                  ),
                                                  onSelected: (selected) {
                                                    if (!selected) return;
                                                    widget.storage
                                                        .obdTimingMode = mode;
                                                    widget.obdService
                                                        .setTimingMode(mode);
                                                    if (conn.isRealHardware) {
                                                      widget.obdService
                                                          .applyTimingModeLive();
                                                    }
                                                  },
                                                ),
                                              );
                                            }).toList(),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            'Timing: ATAT2 + ${timingMode.command} (${timingMode.approxTimeoutLabel})  •  Fast Tier: '
                                            '${conn.isRealHardware ? (multiPid ? "CAN Multi-PID (010C0D11)" : "Single-Frame (1 suffix)") : "Auto Probe on Connect"}',
                                            style: CivicTheme.labelEn(
                                              size: 11,
                                              color: CivicTheme.textMuted,
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  );
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
                const SizedBox(height: 12),
                // Voice Alerts & Read-Only Safety Summary
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: CivicTheme.cardDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Smart Voice Alerts (TTS)',
                            style: CivicTheme.telemetryNumber(size: 16),
                          ),
                          subtitle: Text(
                            'تنبيه صوتي عند ارتفاع الحرارة (>98°C) أو ضعف الشحن (<12.2V) أو خلل الوقود (±12%)',
                            textDirection: TextDirection.rtl,
                            style: CivicTheme.arabic(
                              size: 11.5,
                              color: CivicTheme.textSecondary,
                            ),
                          ),
                          value: widget.storage.voiceAlertsEnabled,
                          activeThumbColor: CivicTheme.civicBlue,
                          onChanged: (val) {
                            widget.storage.voiceAlertsEnabled = val;
                            widget.alertService.voiceEnabled = val;
                          },
                        ),
                      ),
                      const Divider(),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(
                            Icons.shield_outlined,
                            color: CivicTheme.emeraldHealthy,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'My Honda v1.0.3 — Strictly Read-Only (No ECU Writes, Offline-First)',
                              style: CivicTheme.labelEn(
                                size: 12,
                                color: CivicTheme.emeraldHealthy,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
