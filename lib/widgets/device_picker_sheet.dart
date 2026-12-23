import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/obd_service.dart';
import '../theme/civic_theme.dart';
import 'connection_help_dialog.dart';

/// Modal bottom sheet supporting Classic SPP paired adapters, BLE scanning,
/// and offline Demo Mode toggle.
class DevicePickerSheet extends StatefulWidget {
  final ObdService obdService;

  const DevicePickerSheet({super.key, required this.obdService});

  static Future<void> show(BuildContext context, ObdService obdService) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DevicePickerSheet(obdService: obdService),
    );
  }

  @override
  State<DevicePickerSheet> createState() => _DevicePickerSheetState();
}

class _DevicePickerSheetState extends State<DevicePickerSheet> {
  List<ObdDeviceDescriptor> _classicDevices = const [];
  List<ObdDeviceDescriptor> _bleDevices = const [];
  bool _loadingClassic = false;
  bool _scanningBle = false;
  bool _connecting = false;
  String? _error;
  StreamSubscription<List<ObdDeviceDescriptor>>? _bleSub;

  @override
  void initState() {
    super.initState();
    _loadClassicDevices();
  }

  @override
  void dispose() {
    _bleSub?.cancel();
    widget.obdService.stopBleScan();
    super.dispose();
  }

  Future<bool> _ensureBtPermissions() async {
    try {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();
      final connectOk = statuses[Permission.bluetoothConnect]?.isGranted ?? true;
      final scanOk = statuses[Permission.bluetoothScan]?.isGranted ?? true;
      return connectOk && scanOk;
    } catch (_) {
      return true;
    }
  }

  Future<void> _loadClassicDevices() async {
    setState(() {
      _loadingClassic = true;
      _error = null;
    });
    await _ensureBtPermissions();
    final devices = await widget.obdService.getPairedClassicDevices();
    if (!mounted) return;
    setState(() {
      _classicDevices = devices;
      _loadingClassic = false;
    });
  }

  Future<void> _startBleScan() async {
    final ok = await _ensureBtPermissions();
    if (!ok) {
      if (mounted) {
        setState(() => _error = 'Bluetooth permissions required for BLE scan.');
      }
      return;
    }

    await _bleSub?.cancel();
    setState(() {
      _scanningBle = true;
      _bleDevices = const [];
      _error = null;
    });

    _bleSub = widget.obdService.scanBleDevices().listen(
      (list) {
        if (!mounted) return;
        setState(() => _bleDevices = list);
      },
      onError: (Object err) {
        if (!mounted) return;
        setState(() {
          _error = 'BLE scan error: $err';
          _scanningBle = false;
        });
      },
      onDone: () {
        if (!mounted) return;
        setState(() => _scanningBle = false);
      },
    );
  }

  Future<void> _connectDevice(ObdDeviceDescriptor device) async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    final ok = device.isBle
        ? await widget.obdService.connectBle(device)
        : await widget.obdService.connectClassic(device);
    if (!mounted) return;
    setState(() => _connecting = false);
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => _error = widget.obdService.connectionNotifier.value.statusMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conn = widget.obdService.connectionNotifier.value;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.bluetooth, color: CivicTheme.civicBlue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Connect OBD2 Adapter (Read-Only)',
                      style: CivicTheme.telemetryNumber(size: 19),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Connection Guide',
                    onPressed: () => ConnectionHelpDialog.show(context),
                    icon: const Icon(Icons.help_outline, color: CivicTheme.civicBlue),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: CivicTheme.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: conn.mode == ObdConnectionMode.demo
                          ? CivicTheme.amberWarn
                          : CivicTheme.cardSlateElevated,
                      foregroundColor: conn.mode == ObdConnectionMode.demo
                          ? CivicTheme.bgObsidian
                          : CivicTheme.amberWarn,
                    ),
                    onPressed: () {
                      widget.obdService.startDemoMode();
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.science_outlined, size: 18),
                    label: Text(
                      conn.mode == ObdConnectionMode.demo
                          ? 'DEMO ACTIVE'
                          : 'START DEMO MODE',
                    ),
                  ),
                  if (conn.isConnected)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: CivicTheme.typeRRed,
                        side: const BorderSide(color: CivicTheme.typeRRed),
                      ),
                      onPressed: () async {
                        await widget.obdService.disconnect();
                        if (context.mounted) Navigator.pop(context);
                      },
                      icon: const Icon(Icons.link_off, size: 18),
                      label: const Text('DISCONNECT'),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: CivicTheme.cardDecoration(
                    borderColor: CivicTheme.typeRRed.withValues(alpha: 0.6),
                    bgColor: CivicTheme.typeRRed.withValues(alpha: 0.1),
                    radius: 8,
                  ),
                  child: Text(
                    _error!,
                    style: CivicTheme.labelEn(
                      size: 12,
                      color: CivicTheme.typeRRed,
                    ),
                  ),
                ),
              ],
              if (_connecting) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(color: CivicTheme.civicBlue),
              ],
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Classic SPP
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'BLUETOOTH CLASSIC (SPP) — PAIRED',
                              style: CivicTheme.labelEn(
                                size: 12,
                                color: CivicTheme.civicBlue,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _loadingClassic ? null : _loadClassicDevices,
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('Refresh'),
                          ),
                        ],
                      ),
                      if (_loadingClassic)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_classicDevices.isEmpty)
                        _emptyBox(
                          'No paired Bluetooth Classic devices found. Pair ELM327 / Vgate iCar2 in Android Settings first.',
                        )
                      else
                        ..._classicDevices.map(_deviceTile),
                      const SizedBox(height: 14),
                      // BLE
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'BLUETOOTH LOW ENERGY (BLE)',
                              style: CivicTheme.labelEn(
                                size: 12,
                                color: CivicTheme.emeraldHealthy,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _scanningBle ? null : _startBleScan,
                            icon: Icon(
                              _scanningBle ? Icons.radar : Icons.search,
                              size: 16,
                            ),
                            label: Text(_scanningBle ? 'Scanning...' : 'Scan BLE'),
                          ),
                        ],
                      ),
                      if (_bleDevices.isEmpty)
                        _emptyBox(
                          _scanningBle
                              ? 'Searching for BLE OBD2 adapters...'
                              : 'Tap "Scan BLE" to discover Vgate iCar2 BLE adapters.',
                        )
                      else
                        ..._bleDevices.map(_deviceTile),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyBox(String text) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: CivicTheme.cardDecoration(
        bgColor: CivicTheme.bgObsidian,
        radius: 10,
      ),
      child: Text(
        text,
        style: CivicTheme.labelEn(size: 12, color: CivicTheme.textSecondary),
      ),
    );
  }

  Widget _deviceTile(ObdDeviceDescriptor d) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: CivicTheme.cardDecoration(
        bgColor: CivicTheme.bgObsidian,
        radius: 10,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          minTileHeight: 52,
          leading: Icon(
            d.isBle ? Icons.bluetooth_searching : Icons.bluetooth,
            color: d.isBle ? CivicTheme.emeraldHealthy : CivicTheme.civicBlue,
          ),
          title: Text(
            d.name,
            style: CivicTheme.telemetryNumber(size: 15),
          ),
          subtitle: Text(
            '${d.isBle ? "BLE" : "SPP"} • ${d.address}',
            style: CivicTheme.labelEn(size: 11, color: CivicTheme.textSecondary),
          ),
          trailing: const Icon(Icons.chevron_right, color: CivicTheme.textSecondary),
          onTap: _connecting ? null : () => _connectDevice(d),
        ),
      ),
    );
  }
}
