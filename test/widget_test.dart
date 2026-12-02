import 'package:elm327obd/main.dart';
import 'package:elm327obd/state/app_settings.dart';
import 'package:elm327obd/state/calculated_controller.dart';
import 'package:elm327obd/ui/dashboard/gauge_painter.dart';
import 'package:obd_core/obd_core.dart';
import 'package:elm327obd/state/connection_controller.dart';
import 'package:elm327obd/state/connection_settings.dart';
import 'package:elm327obd/state/dashboard_controller.dart';
import 'package:elm327obd/state/diagnostics_controller.dart';
import 'dart:io';

import 'package:elm327obd/state/live_controller.dart';
import 'package:elm327obd/state/recordings_controller.dart';
import 'package:elm327obd/state/theme_controller.dart';
import 'package:elm327obd/ui/dashboard/chart_card.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpFor(WidgetTester tester, Duration total) async {
    const step = Duration(milliseconds: 50);
    for (var t = Duration.zero; t < total; t += step) {
      await tester.pump(step);
    }
  }

  /// Recordings go to a temp folder (no path_provider plugin in tests).
  RecordingsController recs(LiveController live, DiagnosticsController diag, ConnectionController c) =>
      RecordingsController(live, diag, c)..folderOverride = Directory.systemTemp.createTempSync('obdtest');

  Finder nav(String label) =>
      find.descendant(of: find.byType(NavigationRail), matching: find.text(label));

  testWidgets('demo car: connect, status, codes, clear, terminal, disconnect', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = ConnectionController(ConnectionSettings());
    final diag = DiagnosticsController(controller);
    final live = LiveController(diag);
    final dash = DashboardController(live);
    await tester.pumpWidget(ObdApp(controller: controller, diagnostics: diag, live: live, dashboard: dash, theme: ThemeController(), recordings: recs(live, diag, controller), settings: AppSettings()));

    await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
    await pumpFor(tester, const Duration(seconds: 8));
    expect(controller.status, LinkStatus.connected);

    // Jumped to Status, which read the vehicle automatically.
    expect(find.text('Check engine light is ON'), findsOneWidget);
    expect(find.textContaining('2 stored codes'), findsWidgets);
    expect(find.textContaining('Readiness: 6 of 7 monitors complete'), findsOneWidget);

    await tester.tap(nav('Codes'));
    await tester.pump();
    expect(find.text('P0301'), findsOneWidget);
    expect(find.text('Cylinder 1 Misfire Detected'), findsOneWidget);
    expect(find.text('Freeze frame: P0301'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Clear codes'));
    await tester.pumpAndSettle();
    expect(find.text('Clear trouble codes?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Clear codes'));
    await pumpFor(tester, const Duration(seconds: 8));
    expect(find.text('No stored codes'), findsOneWidget);

    await tester.tap(nav('Status'));
    await tester.pump();
    expect(find.text('Check engine light is off'), findsOneWidget);

    await tester.tap(nav('Vehicle'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Read vehicle info'));
    await pumpFor(tester, const Duration(seconds: 5));
    expect(find.text('1HGCM82633A004352'), findsOneWidget);
    expect(find.text('Honda'), findsOneWidget);

    // Live data: start polling, see values, stop.
    await tester.tap(nav('Live'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await pumpFor(tester, const Duration(seconds: 2));
    expect(live.polling, isTrue);
    expect(find.text('Engine RPM'), findsOneWidget);
    expect(live.store[0x0C]!.length, greaterThan(10));
    expect(find.textContaining('req/s'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Stop'));
    await pumpFor(tester, const Duration(milliseconds: 300));
    expect(live.polling, isFalse);

    await tester.tap(nav('Terminal'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '0100');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(find.textContaining('7E906410080000000'), findsOneWidget);

    await tester.tap(nav('Connection'));
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Disconnect'));
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(controller.status, LinkStatus.disconnected);

    await tester.tap(nav('Codes'));
    await tester.pump();
    expect(find.text('No vehicle connected'), findsOneWidget);
  });

  testWidgets('dashboard: grid, full screen, add chart, grid size, swap', (tester) async {
    tester.view.physicalSize = const Size(1600, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = ConnectionController(ConnectionSettings());
    final diag = DiagnosticsController(controller);
    final live = LiveController(diag);
    final dash = DashboardController(live);
    await tester.pumpWidget(ObdApp(controller: controller, diagnostics: diag, live: live, dashboard: dash, theme: ThemeController(), recordings: recs(live, diag, controller), settings: AppSettings()));
    await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
    await pumpFor(tester, const Duration(seconds: 8));

    await tester.tap(nav('Dashboard'));
    await tester.pump();
    expect(live.activeOwner, DashboardController.owner);
    expect(find.byType(ChartCard), findsNWidgets(11)); // Default preset: 11 charts + 1 empty slot
    expect(find.text('Add chart 12'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await pumpFor(tester, const Duration(seconds: 2));
    expect(live.polling, isTrue);
    expect(live.store[0x0C]!.length, greaterThan(5));
    expect(live.store[0x05], isNotNull); // dashboard PIDs are polled

    // Double-click the RPM chart: full screen.
    final plot = tester.getCenter(find.byType(ChartCard).first) + const Offset(0, 30);
    await tester.tapAt(plot);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(plot);
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(dash.maximized, 0);
    expect(find.byType(ChartCard), findsOneWidget);

    // Esc restores the grid.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pumpFor(tester, const Duration(milliseconds: 400));
    expect(dash.maximized, isNull);
    expect(find.byType(ChartCard), findsNWidgets(11));

    // Add a chart in the empty slot through the dialog.
    await tester.tap(find.text('Add chart 12'));
    await pumpFor(tester, const Duration(milliseconds: 400));
    expect(find.text('New chart'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Add PID'));
    await pumpFor(tester, const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField).last, 'fuel tank');
    await pumpFor(tester, const Duration(milliseconds: 200));
    await tester.tap(find.text('Fuel tank level'));
    await pumpFor(tester, const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await pumpFor(tester, const Duration(seconds: 1));
    expect(dash.layout.slots[11]!.series.single.pid, 0x2F);
    expect(find.byType(ChartCard), findsNWidgets(12));
    expect(live.store[0x2F], isNotNull);

    // Swap (what drag-and-drop does) and grid size.
    final first = dash.layout.slots[0]!.id;
    dash.swap(0, 1);
    expect(dash.layout.slots[1]!.id, first);
    dash.setGrid(2, 2);
    await pumpFor(tester, const Duration(milliseconds: 300));
    expect(find.byType(ChartCard), findsNWidgets(4));

    // Don't await: in fake time the poll in flight only finishes while pumping.
    live.stop();
    await pumpFor(tester, const Duration(milliseconds: 300));
    expect(live.polling, isFalse);
  });

  testWidgets('link drop: reconnects automatically and resumes live data', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = ConnectionController(ConnectionSettings());
    final diag = DiagnosticsController(controller);
    final live = LiveController(diag);
    final dash = DashboardController(live);
    await tester.pumpWidget(
        ObdApp(controller: controller, diagnostics: diag, live: live, dashboard: dash, theme: ThemeController(), recordings: recs(live, diag, controller), settings: AppSettings()));
    await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
    await pumpFor(tester, const Duration(seconds: 8));
    await tester.tap(nav('Live'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await pumpFor(tester, const Duration(seconds: 1));
    expect(live.polling, isTrue);

    // The adapter disappears.
    controller.elm!.transport.close();
    await pumpFor(tester, const Duration(milliseconds: 300));
    expect(controller.status, LinkStatus.reconnecting);
    expect(find.textContaining('Reconnecting'), findsWidgets);

    // First retry after 2 s succeeds against the demo car.
    await pumpFor(tester, const Duration(seconds: 6));
    expect(controller.status, LinkStatus.connected);
    await pumpFor(tester, const Duration(seconds: 6));
    expect(live.polling, isTrue, reason: 'live data resumes after reconnecting');
    final before = live.store[0x0C]!.totalSamples;
    await pumpFor(tester, const Duration(seconds: 1));
    expect(live.store[0x0C]!.totalSamples, greaterThan(before));

    // Not awaited: in fake time these only finish while the test pumps.
    live.stop();
    controller.disconnect();
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(controller.status, LinkStatus.disconnected);
  });

  testWidgets('user disconnect does not trigger a reconnect', (tester) async {
    final controller = ConnectionController(ConnectionSettings());
    controller.connect(save: false);
    await pumpFor(tester, const Duration(seconds: 3));
    expect(controller.status, LinkStatus.connected);
    controller.disconnect();
    await pumpFor(tester, const Duration(seconds: 5));
    expect(controller.status, LinkStatus.disconnected);
  });

  testWidgets('record a drive, list it, replay it', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = ConnectionController(ConnectionSettings());
    final diag = DiagnosticsController(controller);
    final live = LiveController(diag);
    final dash = DashboardController(live);
    final rec = recs(live, diag, controller);
    await tester.pumpWidget(ObdApp(
        controller: controller, diagnostics: diag, live: live, dashboard: dash, theme: ThemeController(), recordings: rec, settings: AppSettings()));
    await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
    await pumpFor(tester, const Duration(seconds: 8));

    // Start polling in fake time; file I/O needs real time (runAsync).
    await tester.tap(nav('Live'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await pumpFor(tester, const Duration(milliseconds: 500));
    final err = await tester.runAsync(() => rec.startRecording());
    expect(err, isNull);
    expect(rec.recording, isTrue);
    expect(live.polling, isTrue, reason: 'recording starts polling');
    await pumpFor(tester, const Duration(seconds: 2));
    expect(rec.writer!.samples, greaterThan(10));
    await tester.runAsync(() => rec.stopRecording());
    expect(rec.recording, isFalse);
    expect(rec.entries, hasLength(1));
    final entry = rec.entries.single;
    expect(entry.samples, greaterThan(10));
    expect(entry.pids, contains(0x0C));
    expect(entry.vin, '1HGCM82633A004352');

    await tester.tap(nav('Logs'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    expect(find.textContaining('values'), findsWidgets);

    // Replay (stop polling in fake time first; a poll in flight only
    // finishes while the test pumps).
    live.stop();
    await pumpFor(tester, const Duration(milliseconds: 300));
    expect(live.polling, isFalse);
    final replayErr = await tester.runAsync(() => rec.replay(entry));
    expect(replayErr, isNull);
    expect(live.replaying, isTrue);
    expect(live.polling, isFalse);
    expect(live.supported, entry.pids);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pump();
    expect(live.store[0x0C]!.length, greaterThan(0));
    expect(find.text('Exit replay'), findsWidgets);
    live.stopReplay();
    expect(live.replaying, isFalse);
    await pumpFor(tester, const Duration(milliseconds: 200));

    controller.disconnect();
    await pumpFor(tester, const Duration(milliseconds: 500));
  });

  testWidgets('calculated values on Live; gauges on the dashboard', (tester) async {
    tester.view.physicalSize = const Size(1600, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = ConnectionController(ConnectionSettings());
    final diag = DiagnosticsController(controller);
    final live = LiveController(diag);
    final calc = CalculatedController(live);
    final dash = DashboardController(live);
    await tester.pumpWidget(ObdApp(
        controller: controller,
        diagnostics: diag,
        live: live,
        dashboard: dash,
        theme: ThemeController(),
        recordings: recs(live, diag, controller),
        settings: AppSettings(),
        calculated: calc));
    await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
    await pumpFor(tester, const Duration(seconds: 8));

    // Boost is supported because MAP and baro are; watching it polls both.
    const boost = firstCalculatedPid + 2;
    expect(live.supported, contains(boost));
    live.setWatched({boost});
    await tester.tap(nav('Live'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await pumpFor(tester, const Duration(seconds: 2));
    expect(live.store[0x0B]!.length, greaterThan(5), reason: 'input polled');
    expect(live.store[boost]!.length, greaterThan(5), reason: 'value computed');
    expect(live.store[boost]!.latestValue, closeTo(live.store[0x0B]!.latestValue! - 101, 1e-6));
    expect(find.text('Boost pressure'), findsOneWidget);

    // A user formula: saved, registered, deletable.
    final id = calc.nextUserId();
    await tester.runAsync(() => calc.put(CalculatedPid(id: id, name: 'Half RPM', unit: 'rpm', formula: '{0C} / 2')));
    expect(pidDefOf(id)!.name, 'Half RPM');
    await tester.runAsync(() => calc.delete(id));
    expect(pidDefOf(id), isNull);

    // Gauges layout.
    live.stop();
    await pumpFor(tester, const Duration(milliseconds: 300));
    final gaugesIndex = dash.layouts.indexWhere((l) => l.name == 'Gauges');
    expect(gaugesIndex, greaterThanOrEqualTo(0));
    dash.selectLayout(gaugesIndex);
    await tester.tap(nav('Dashboard'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await pumpFor(tester, const Duration(seconds: 2));
    final painters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<GaugePainter>()
        .toList();
    expect(painters, hasLength(6));
    expect(painters.where((p) => p.value != null).length, greaterThanOrEqualTo(5));
    expect(tester.takeException(), isNull);

    live.stop();
    controller.disconnect();
    await pumpFor(tester, const Duration(milliseconds: 500));
  });
}
