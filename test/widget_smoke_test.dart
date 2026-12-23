import 'package:civic_r16a_telemetry/main.dart';
import 'package:civic_r16a_telemetry/services/alert_service.dart';
import 'package:civic_r16a_telemetry/services/obd_service.dart';
import 'package:civic_r16a_telemetry/services/storage_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    required Size size,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final obd = ObdService();
    final storage = StorageService();
    final alerts = AlertService();
    obd.startDemoMode();

    addTearDown(() {
      obd.dispose();
      alerts.dispose();
      storage.dispose();
    });

    await tester.pumpWidget(
      CivicTelemetryApp(
        obdService: obd,
        storage: storage,
        alertService: alerts,
        ownsServices: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('renders all 5 tabs in landscape head-unit mode (1024x600)', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(1024, 600));

    expect(find.text('DEMO MODE'), findsOneWidget);
    expect(find.text('RPM'), findsOneWidget);
    expect(find.text('COOLANT'), findsOneWidget);

    // Navigate all 5 NavigationRail tabs cleanly with zero exceptions
    for (final label in ['Health', 'Diag', 'Maint', 'Perf', 'Dash']) {
      await tester.tap(find.text(label));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }

    // Confirm no Clear/Reset ECU buttons exist
    expect(find.textContaining('Clear Check Engine'), findsNothing);
    expect(find.textContaining('Reset ECU'), findsNothing);
    expect(find.textContaining('Clear DTC'), findsNothing);
  });

  testWidgets('renders cleanly in portrait smartphone mode (412x915) & toggles HUD', (
    tester,
  ) async {
    await pumpApp(tester, size: const Size(412, 915));

    expect(find.text('DEMO MODE'), findsOneWidget);

    // Toggle HUD mirror mode on and off
    await tester.tap(find.byTooltip('HUD Mirror Mode'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('HUD Mirror Mode'));
    await tester.pump(const Duration(milliseconds: 250));

    // Switch through bottom NavigationBar tabs
    await tester.tap(find.text('Diag'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('READ-ONLY DIAGNOSTIC MODE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
