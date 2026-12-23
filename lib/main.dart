import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'screens/home_shell.dart';
import 'services/alert_service.dart';
import 'services/obd_service.dart';
import 'services/storage_service.dart';
import 'theme/civic_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Dark automotive system chrome matching #080A0E Obsidian Black
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: CivicTheme.bgObsidian,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: CivicTheme.cardSlate,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final storage = StorageService();
  await storage.init();

  final obdService = ObdService()
    ..setProtocolPreference(storage.obdProtocolPreference)
    ..setTimingMode(storage.obdTimingMode);
  final alertService = AlertService();

  runApp(
    CivicTelemetryApp(
      obdService: obdService,
      storage: storage,
      alertService: alertService,
    ),
  );
}

class CivicTelemetryApp extends StatefulWidget {
  final ObdService obdService;
  final StorageService storage;
  final AlertService alertService;
  final bool ownsServices;

  const CivicTelemetryApp({
    super.key,
    required this.obdService,
    required this.storage,
    required this.alertService,
    this.ownsServices = true,
  });

  @override
  State<CivicTelemetryApp> createState() => _CivicTelemetryAppState();
}

class _CivicTelemetryAppState extends State<CivicTelemetryApp> {
  @override
  void dispose() {
    if (widget.ownsServices) {
      widget.obdService.dispose();
      widget.alertService.dispose();
      widget.storage.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My Honda',
      debugShowCheckedModeBanner: false,
      theme: CivicTheme.buildTheme(),
      home: HomeShell(
        obdService: widget.obdService,
        storage: widget.storage,
        alertService: widget.alertService,
      ),
    );
  }
}
