import 'package:material_ui/material_ui.dart';

import '../../app_info.dart';
import '../../state/app_settings.dart';
import '../../state/calculated_controller.dart';
import '../../state/connection_controller.dart';
import '../../state/theme_controller.dart';
import '../../state/units.dart';
import '../common/page_frame.dart';
import 'calculated_section.dart';

/// Keyboard shortcuts, shown here and handled by the app shell.
const keyboardShortcuts = [
  ('Ctrl + R  or  F5', 'Read again (Status, Codes, Readiness, Vehicle, Logs)'),
  ('Ctrl + P', 'Start / stop live data (Dashboard, Live)'),
  ('Ctrl + E', 'Export diagnostic report'),
  ('Ctrl + 1 … 9', 'Go to page 1 … 9 in the side bar'),
  ('Ctrl + ,', 'Settings'),
  ('1 … 9', 'Dashboard: chart 1 … 9 full screen'),
  ('Esc', 'Dashboard: leave full screen'),
  ('Space', 'Dashboard: freeze / resume the view'),
];

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    required this.theme,
    required this.connection,
    this.calculated,
  });

  final AppSettings settings;
  final ThemeController theme;
  final ConnectionController connection;
  final CalculatedController? calculated;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([settings, theme, units, connection]),
      builder: (context, _) {
        final outline = Theme.of(context).colorScheme.outline;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TitledCard(
                      title: 'Appearance',
                      icon: Icons.palette_outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('Theme'),
                          const SizedBox(height: 8),
                          SegmentedButton<ThemeMode>(
                            segments: const [
                              ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined), label: Text('Light')),
                              ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), label: Text('Dark')),
                              ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_outlined), label: Text('System')),
                            ],
                            selected: {theme.mode},
                            onSelectionChanged: (s) => theme.set(s.first),
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<UnitSystem>(
                            key: ValueKey(units.system),
                            initialValue: units.system,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Units'),
                            items: [
                              for (final u in UnitSystem.values) DropdownMenuItem(value: u, child: Text(u.label)),
                            ],
                            onChanged: (u) => units.set(u!),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Recordings are always saved in metric units, as the vehicle reports them.',
                            style: TextStyle(color: outline, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TitledCard(
                      title: 'Connection',
                      icon: Icons.cable,
                      child: Column(
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Connect when the app starts'),
                            subtitle: Text('Uses the last connection (${connection.settings.kind.label}).'),
                            value: settings.autoConnect,
                            onChanged: (v) => settings.update(autoConnect: v),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Reconnect automatically'),
                            subtitle: const Text('If a working link drops, retry for about 30 s and resume live data.'),
                            value: connection.settings.autoReconnect,
                            onChanged: connection.setAutoReconnect,
                          ),
                          if (AppSettings.isPhone)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Keep the screen on while connected'),
                              value: settings.keepScreenOn,
                              onChanged: (v) => settings.update(keepScreenOn: v),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TitledCard(
                      title: 'Live data',
                      icon: Icons.speed,
                      child: Column(
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Several PIDs per request'),
                            subtitle: const Text('Up to 6 PIDs per request on CAN cars. Much faster; '
                                'switched off automatically if the car rejects it.'),
                            value: settings.batchPids,
                            onChanged: (v) => settings.update(batchPids: v),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Fast replies (response-count hint)'),
                            subtitle: const Text('Tells the adapter how many replies to expect so it answers '
                                'sooner. Switched off automatically for clones that reject it.'),
                            value: settings.responseHint,
                            onChanged: (v) => settings.update(responseHint: v),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text('Takes effect the next time live data starts.',
                                style: TextStyle(color: outline, fontSize: 12)),
                          ),
                        ],
                      ),
                    ),
                    if (calculated != null) ...[
                      const SizedBox(height: 12),
                      CalculatedSection(calc: calculated!),
                    ],
                    if (!AppSettings.isPhone) ...[
                      const SizedBox(height: 12),
                      TitledCard(
                        title: 'Keyboard shortcuts',
                        icon: Icons.keyboard_outlined,
                        child: InfoTable(rows: keyboardShortcuts, labelWidth: 170),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TitledCard(
                      title: 'About',
                      icon: Icons.info_outline,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$appName $appVersion'),
                          const SizedBox(height: 4),
                          Text(
                            'OBD-II diagnostics for ELM327 adapters. Reading and clearing codes is safe; '
                            'do not operate the app while driving.',
                            style: TextStyle(color: outline),
                          ),
                          Text('License: GNU GPL v3.0 or later', style: TextStyle(color: outline)),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () => showLicensePage(
                              context: context,
                              applicationName: appName,
                              applicationVersion: appVersion,
                              applicationLegalese: appLicenseNotice,
                            ),
                            icon: const Icon(Icons.gavel_outlined),
                            label: const Text('Open-source licenses'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
