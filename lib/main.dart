import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

import 'platform/ble_transport.dart';
import 'platform/classic_bluetooth.dart';
import 'app_info.dart';
import 'state/app_settings.dart';
import 'state/calculated_controller.dart';
import 'state/connection_controller.dart';
import 'state/connection_settings.dart';
import 'state/dashboard_controller.dart';
import 'state/diagnostics_controller.dart';
import 'state/live_controller.dart';
import 'state/recordings_controller.dart';
import 'state/theme_controller.dart';
import 'state/units.dart';
import 'ui/shell/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await ConnectionSettings.load();
  final controller = ConnectionController(settings);
  final diagnostics = DiagnosticsController(controller);
  final live = LiveController(diagnostics);
  // Calculated values must be registered before dashboard layouts load.
  final calculated = CalculatedController(live);
  await calculated.load();
  final dashboard = DashboardController(live);
  final theme = ThemeController();
  final recordings = RecordingsController(live, diagnostics, controller);
  final appSettings = AppSettings();
  await appSettings.load();
  live.appSettings = appSettings;
  appSettings.bindWakelock(controller);
  var debugConnect = false;

  // Debug builds only, handy for development and screenshots:
  //   ELM_AUTOCONNECT=1  connect with the saved settings at start-up
  //   ELM_DEMO=1         connect to the demo car (settings are not saved)
  //   ELM_START_PAGE=... first page (status, codes, readiness, live, ...)
  //   ELM_LIVE=1         start live-data polling once connected
  //   ELM_MAXIMIZE=n     show dashboard chart n (1-12) full screen
  //   ELM_THEME=light|dark|system  theme for this session (not saved)
  //   ELM_BLE_SCAN=1     scan for Bluetooth LE devices, print them, exit
  //   ELM_BT_CLASSIC_SCAN=1  list paired + nearby Classic devices, exit
  //                      (with ELM_BT_CONNECT=AA:BB:..: also try to connect)
  //   ELM_DATA_DIR=dir   keep recordings and reports in dir instead
  //   ELM_REPLAY=file    replay this recording at start-up
  //   ELM_LAYOUT=name    select this dashboard layout
  String? startPage;
  if (kDebugMode) {
    final env = Platform.environment;
    startPage = env['ELM_START_PAGE'];
    if (env['ELM_BT_CLASSIC_SCAN'] == '1') {
      try {
        for (final d in await ClassicBluetooth.paired()) {
          stdout.writeln('PAIRED ${d.address}  ${d.name}');
        }
        final found = await ClassicBluetooth.discover().last;
        for (final d in found) {
          stdout.writeln('FOUND  ${d.address}  ${d.rssi ?? '?'} dBm  ${d.name}${d.paired ? '  (paired)' : ''}'
              '${d.likelyObd ? '  <- OBD?' : ''}');
        }
        final target = env['ELM_BT_CONNECT'];
        if (target != null) {
          stdout.writeln('Connecting to $target ...');
          final sw = Stopwatch()..start();
          try {
            final t = ClassicBluetooth.transport(address: target);
            await t.open();
            stdout.writeln('CONNECTED after ${sw.elapsedMilliseconds} ms');
            await t.close();
          } catch (e) {
            stdout.writeln('CONNECT FAILED after ${sw.elapsedMilliseconds} ms: $e');
          }
        }
      } catch (e) {
        stdout.writeln('Classic scan failed: $e');
      }
      exit(0);
    }
    if (env['ELM_BLE_SCAN'] == '1') {
      try {
        final found = await BleTransport.scan().last;
        for (final d in found) {
          stdout.writeln(
              'BLE ${d.id}  ${d.rssi ?? '?'} dBm  ${d.name ?? '(unnamed)'}'
              '${d.likelyObd ? '  <- OBD?' : ''}');
        }
        stdout.writeln('BLE scan done: ${found.length} devices');
      } catch (e) {
        stdout.writeln('BLE scan failed: $e');
      }
      exit(0);
    }
    final forcedTheme = ThemeMode.values.asNameMap()[env['ELM_THEME']];
    if (forcedTheme != null) theme.force(forcedTheme);
    if (env['ELM_DEMO'] == '1') {
      // Use the demo car this session without touching the saved settings.
      settings.kind = TransportKind.demo;
      controller.connect(save: false);
      debugConnect = true;
    } else if (env['ELM_AUTOCONNECT'] == '1') {
      controller.connect();
      debugConnect = true;
    }
    final layoutName = env['ELM_LAYOUT'];
    if (layoutName != null) {
      void pickLayout() {
        if (!dashboard.loaded) return;
        dashboard.removeListener(pickLayout);
        final i = dashboard.layouts.indexWhere((l) => l.name == layoutName);
        if (i >= 0) dashboard.selectLayout(i);
      }
      dashboard.addListener(pickLayout);
      pickLayout(); // already loaded?
    }
    final max = int.tryParse(env['ELM_MAXIMIZE'] ?? '');
    if (max != null) {
      void maximizeWhenLoaded() {
        if (!dashboard.loaded) return;
        dashboard.removeListener(maximizeWhenLoaded);
        dashboard.toggleMaximized(max - 1);
      }

      dashboard.addListener(maximizeWhenLoaded);
      maximizeWhenLoaded();
    }
    final replay = env['ELM_REPLAY'];
    if (replay != null) {
      RecordingFormat.load(File(replay))
          .then((r) => live.startReplay(r, File(replay).uri.pathSegments.last));
    }
    if (env['ELM_LIVE'] == '1') {
      void autoStart() {
        if (live.available && live.supported.isNotEmpty && !live.polling) {
          live.removeListener(autoStart);
          live.start();
        }
      }

      live.addListener(autoStart);
    }
  }
  if (appSettings.autoConnect && !debugConnect) controller.connect();
  runApp(ObdApp(
    controller: controller,
    diagnostics: diagnostics,
    live: live,
    dashboard: dashboard,
    theme: theme,
    recordings: recordings,
    settings: appSettings,
    calculated: calculated,
    startPage: startPage,
  ));
}

class ObdApp extends StatelessWidget {
  const ObdApp({
    super.key,
    required this.controller,
    required this.diagnostics,
    required this.live,
    required this.dashboard,
    required this.theme,
    required this.recordings,
    required this.settings,
    this.calculated,
    this.startPage,
  });

  final ConnectionController controller;
  final DiagnosticsController diagnostics;
  final LiveController live;
  final DashboardController dashboard;
  final ThemeController theme;

  final RecordingsController recordings;
  final AppSettings settings;
  final CalculatedController? calculated;
  final String? startPage;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2E7D9A);
    return ListenableBuilder(
      listenable: Listenable.merge([theme, units]),
      builder: (context, _) => MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        themeMode: theme.mode,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: seed),
          useMaterial3: true,
        ),
        darkTheme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
              seedColor: seed, brightness: Brightness.dark),
          useMaterial3: true,
        ),
        home: AppShell(
          controller: controller,
          diagnostics: diagnostics,
          live: live,
          dashboard: dashboard,
          theme: theme,
          recordings: recordings,
          settings: settings,
          calculated: calculated,
          startPage: startPage,
        ),
      ),
    );
  }
}
