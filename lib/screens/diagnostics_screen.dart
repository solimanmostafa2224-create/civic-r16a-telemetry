import 'package:material_ui/material_ui.dart';

import '../models/diagnostic_models.dart';
import '../services/alert_service.dart';
import '../services/obd_service.dart';
import '../services/storage_service.dart';
import '../theme/civic_theme.dart';

/// Strictly READ-ONLY Diagnostics screen:
/// Modes 03 (Stored), 07 (Pending), 0A (Permanent), Mode 02 (Freeze Frame),
/// Mode 01 01 (I/M Readiness), Mode 09 (Vehicle Info), and local Fault History.
///
/// NO fault clearing or ECU reset capability exists anywhere in this screen or app.
class DiagnosticsScreen extends StatefulWidget {
  final ObdService obdService;
  final StorageService storage;
  final AlertService alertService;

  const DiagnosticsScreen({
    super.key,
    required this.obdService,
    required this.storage,
    required this.alertService,
  });

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  DiagnosticScanResult? _scan;
  bool _scanning = false;

  Future<void> _runScan() async {
    setState(() => _scanning = true);
    final result = await widget.obdService.runReadOnlyDiagnosticScan();
    if (result.allDtcs.isNotEmpty) {
      final existingCodes = widget.storage.faultHistory.map((e) => e.code).toSet();
      widget.storage.appendFaultHistory(result.allDtcs);
      for (final dtc in result.allDtcs) {
        if (!existingCodes.contains(dtc.code)) {
          widget.alertService.notifyNewDtc(dtc.code);
          break;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _scan = result;
      _scanning = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Read-only safety banner & scan trigger
            Container(
              padding: const EdgeInsets.all(14),
              decoration: CivicTheme.cardDecoration(
                borderColor: CivicTheme.emeraldHealthy.withValues(alpha: 0.45),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 10,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.verified_user_outlined,
                            color: CivicTheme.emeraldHealthy,
                            size: 20,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'READ-ONLY DIAGNOSTIC MODE',
                            style: CivicTheme.telemetryNumber(
                              size: 18,
                              color: CivicTheme.emeraldHealthy,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'وضع القراءة فقط الآمن — فحص بدون تعديل أو مسح أكواد الكمبيوتر',
                        textDirection: TextDirection.rtl,
                        style: CivicTheme.arabic(
                          size: 12,
                          color: CivicTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: _scanning ? null : _runScan,
                    icon: _scanning
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.search, size: 20),
                    label: Text(_scanning ? 'SCANNING...' : 'SCAN ECU (READ-ONLY)'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _buildDtcSection(),
            const SizedBox(height: 12),
            _buildFreezeFrameAndReadiness(),
            const SizedBox(height: 12),
            _buildVehicleInfoCard(),
            const SizedBox(height: 12),
            _buildFaultHistoryCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildDtcSection() {
    final scan = _scan;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CivicTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'TROUBLE CODES (MODE 03 / 07 / 0A)',
            style: CivicTheme.labelEn(size: 12, color: CivicTheme.civicBlue),
          ),
          const SizedBox(height: 8),
          if (scan == null)
            Text(
              'Tap "SCAN ECU (READ-ONLY)" to read Stored, Pending, and Permanent codes from the Civic ECU.',
              style: CivicTheme.labelEn(
                size: 13,
                color: CivicTheme.textSecondary,
              ),
            )
          else if (scan.allDtcs.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: CivicTheme.cardDecoration(
                bgColor: CivicTheme.emeraldHealthy.withValues(alpha: 0.08),
                borderColor: CivicTheme.emeraldHealthy.withValues(alpha: 0.4),
                radius: 10,
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle, color: CivicTheme.emeraldHealthy),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'No Trouble Codes Found — لا توجد أكواد أعطال مسجلة',
                      style: CivicTheme.arabic(
                        size: 13,
                        color: CivicTheme.emeraldHealthy,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            ...scan.allDtcs.map(_dtcCard),
        ],
      ),
    );
  }

  Widget _dtcCard(DtcCode dtc) {
    final color = switch (dtc.category) {
      DtcCategory.stored => CivicTheme.typeRRed,
      DtcCategory.pending => CivicTheme.amberWarn,
      DtcCategory.permanent => CivicTheme.typeRRedAccent,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: CivicTheme.cardDecoration(
        bgColor: CivicTheme.bgObsidian,
        borderColor: color.withValues(alpha: 0.5),
        radius: 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  dtc.code,
                  style: CivicTheme.gaugeOrbitron(size: 16, color: color),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  dtc.category.labelEn,
                  style: CivicTheme.labelEn(size: 11, color: color),
                ),
              ),
              Text(
                dtc.category.labelAr,
                textDirection: TextDirection.rtl,
                style: CivicTheme.arabic(size: 11, color: CivicTheme.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            dtc.titleEn,
            style: CivicTheme.telemetryNumber(size: 15),
          ),
          Text(
            dtc.titleAr,
            textDirection: TextDirection.rtl,
            style: CivicTheme.arabic(size: 13, color: CivicTheme.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            dtc.adviceAr,
            textDirection: TextDirection.rtl,
            style: CivicTheme.arabic(size: 12, color: CivicTheme.civicBlue),
          ),
        ],
      ),
    );
  }

  Widget _buildFreezeFrameAndReadiness() {
    final ff = _scan?.freezeFrame;
    final monitors = _scan?.readinessMonitors ?? const [];

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: CivicTheme.cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'FREEZE FRAME DATA (MODE 02)',
                style: CivicTheme.labelEn(size: 12, color: CivicTheme.civicBlue),
              ),
              const SizedBox(height: 8),
              if (ff == null || !ff.hasData)
                Text(
                  'No freeze frame snapshot recorded.',
                  style: CivicTheme.labelEn(
                    size: 12.5,
                    color: CivicTheme.textSecondary,
                  ),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _kvTile('TRIGGER DTC', ff.dtcCode ?? '--', CivicTheme.amberWarn),
                    _kvTile(
                      'RPM',
                      ff.rpm?.toStringAsFixed(0) ?? '--',
                      CivicTheme.civicBlue,
                    ),
                    _kvTile(
                      'SPEED',
                      ff.speedKmh != null ? '${ff.speedKmh!.toStringAsFixed(0)} km/h' : '--',
                      CivicTheme.textPrimary,
                    ),
                    _kvTile(
                      'COOLANT',
                      ff.coolantC != null ? '${ff.coolantC!.toStringAsFixed(0)}°C' : '--',
                      CivicTheme.emeraldHealthy,
                    ),
                    _kvTile(
                      'LOAD',
                      ff.engineLoadPct != null
                          ? '${ff.engineLoadPct!.toStringAsFixed(0)}%'
                          : '--',
                      CivicTheme.civicBlue,
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: CivicTheme.cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'I/M READINESS MONITORS (01 01)',
                style: CivicTheme.labelEn(size: 12, color: CivicTheme.civicBlue),
              ),
              const SizedBox(height: 8),
              if (monitors.isEmpty)
                Text(
                  'Run a scan to inspect Misfire, Fuel, Catalyst, O2, EGR & EVAP readiness.',
                  style: CivicTheme.labelEn(
                    size: 12.5,
                    color: CivicTheme.textSecondary,
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: monitors.map((m) {
                    final (label, color) = switch (m.state) {
                      ReadinessState.ready => ('READY', CivicTheme.emeraldHealthy),
                      ReadinessState.notReady => ('NOT READY', CivicTheme.amberWarn),
                      ReadinessState.notApplicable => ('N/A', CivicTheme.textMuted),
                    };
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: color.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.nameEn,
                            style: CivicTheme.telemetryNumber(size: 13),
                          ),
                          Text(
                            '$label • ${m.nameAr}',
                            style: CivicTheme.arabic(size: 10.5, color: color),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _kvTile(String label, String value, Color color) {
    return Container(
      constraints: const BoxConstraints(minWidth: 110),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: CivicTheme.cardDecoration(
        bgColor: CivicTheme.bgObsidian,
        radius: 8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: CivicTheme.labelEn(size: 10, color: CivicTheme.textMuted),
          ),
          Text(
            value,
            style: CivicTheme.telemetryNumber(size: 18, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildVehicleInfoCard() {
    final info = _scan?.vehicleInfo ?? VehicleInfo.unknown;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CivicTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'VEHICLE INFO (MODE 09 — READ-ONLY)',
            style: CivicTheme.labelEn(size: 12, color: CivicTheme.civicBlue),
          ),
          const SizedBox(height: 8),
          _infoRow('VIN (09 02)', info.vin),
          _infoRow('Calibration ID (09 04)', info.calibrationId),
          _infoRow('CVN (09 06)', info.cvn),
          _infoRow('CAN Protocol (ATDP)', info.protocol),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: CivicTheme.labelEn(size: 12, color: CivicTheme.textSecondary),
            ),
          ),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: CivicTheme.telemetryNumber(
                size: 15,
                color: CivicTheme.civicBlue,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFaultHistoryCard() {
    return ValueListenableBuilder<int>(
      valueListenable: widget.storage.dataVersion,
      builder: (context, _, _) {
        final history = widget.storage.faultHistory;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: CivicTheme.cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'LOCAL FAULT HISTORY LOG (ARCHIVE)',
                style: CivicTheme.labelEn(size: 12, color: CivicTheme.textSecondary),
              ),
              const SizedBox(height: 8),
              if (history.isEmpty)
                Text(
                  'No faults logged yet on this device.',
                  style: CivicTheme.labelEn(
                    size: 12.5,
                    color: CivicTheme.textMuted,
                  ),
                )
              else
                ...history.take(15).map((h) {
                  final dt =
                      '${h.detectedAt.year}-${h.detectedAt.month.toString().padLeft(2, '0')}-${h.detectedAt.day.toString().padLeft(2, '0')} '
                      '${h.detectedAt.hour.toString().padLeft(2, '0')}:${h.detectedAt.minute.toString().padLeft(2, '0')}';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.all(10),
                    decoration: CivicTheme.cardDecoration(
                      bgColor: CivicTheme.bgObsidian,
                      radius: 8,
                    ),
                    child: Row(
                      children: [
                        Text(
                          h.code,
                          style: CivicTheme.gaugeOrbitron(
                            size: 14,
                            color: CivicTheme.amberWarn,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                h.titleEn,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: CivicTheme.labelEn(
                                  size: 12,
                                  color: CivicTheme.textPrimary,
                                ),
                              ),
                              Text(
                                h.titleAr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textDirection: TextDirection.rtl,
                                style: CivicTheme.arabic(
                                  size: 11,
                                  color: CivicTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          dt,
                          style: CivicTheme.labelEn(
                            size: 10.5,
                            color: CivicTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }
}
