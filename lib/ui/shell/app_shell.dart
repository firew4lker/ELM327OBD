import 'package:material_ui/material_ui.dart';

import 'package:flutter/services.dart';

import '../../state/app_settings.dart';
import '../../state/calculated_controller.dart';
import '../../state/connection_controller.dart';
import '../../state/dashboard_controller.dart';
import '../../state/diagnostics_controller.dart';
import '../../report/export_report.dart';
import '../../state/live_controller.dart';
import '../../state/recordings_controller.dart';
import '../../state/theme_controller.dart';
import '../codes/codes_page.dart';
import '../connection/connection_page.dart';
import '../dashboard/dashboard_page.dart';
import '../live/live_page.dart';
import '../logs/logs_page.dart';
import '../settings/settings_page.dart';
import '../readiness/readiness_page.dart';
import '../status/status_page.dart';
import '../terminal/terminal_page.dart';
import '../vehicle/vehicle_page.dart';
import 'status_chip.dart';

/// Adaptive navigation: side rail on wide screens; on phones a bottom bar
/// with the main pages plus "More".
class AppShell extends StatefulWidget {
  const AppShell({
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

  /// Name of the first page to show (see `_Dest`), e.g. "codes".
  final String? startPage;

  @override
  State<AppShell> createState() => _AppShellState();
}

enum _Dest {
  status(Icons.speed_outlined, Icons.speed, 'Status'),
  codes(Icons.warning_amber_outlined, Icons.warning_amber, 'Codes'),
  dashboard(Icons.dashboard_outlined, Icons.dashboard, 'Dashboard'),
  readiness(Icons.fact_check_outlined, Icons.fact_check, 'Readiness'),
  live(Icons.show_chart_outlined, Icons.show_chart, 'Live'),
  vehicle(Icons.directions_car_outlined, Icons.directions_car, 'Vehicle'),
  logs(Icons.folder_outlined, Icons.folder, 'Logs'),
  connection(Icons.cable_outlined, Icons.cable, 'Connection'),
  terminal(Icons.terminal_outlined, Icons.terminal, 'Terminal'),
  settings(Icons.settings_outlined, Icons.settings, 'Settings');

  const _Dest(this.icon, this.selected, this.label);
  final IconData icon;
  final IconData selected;
  final String label;
}

/// Bottom-bar pages on phones; the rest live under "More".
const _phoneMain = [_Dest.status, _Dest.codes, _Dest.dashboard, _Dest.live];

class _AppShellState extends State<AppShell> {
  _Dest _dest = _Dest.connection;
  LinkStatus _lastStatus = LinkStatus.disconnected;

  @override
  void initState() {
    super.initState();
    _dest = _Dest.values.asNameMap()[widget.startPage] ?? _Dest.connection;
    _setPollingOwner(_dest);
    widget.controller.addListener(_onConnection);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    widget.controller.removeListener(_onConnection);
    super.dispose();
  }

  /// Jump to Status when a connection to a responding vehicle succeeds.
  void _onConnection() {
    final s = widget.controller.status;
    if (s == LinkStatus.connected &&
        _lastStatus != LinkStatus.connected &&
        _dest == _Dest.connection &&
        widget.controller.info?.vehicleResponded == true) {
      _go(_Dest.status);
    }
    _lastStatus = s;
  }

  /// Live data polls the PIDs of the chart page being looked at.
  void _setPollingOwner(_Dest d) {
    if (d == _Dest.live) widget.live.setActiveOwner('live');
    if (d == _Dest.dashboard) {
      widget.live.setActiveOwner(DashboardController.owner);
    }
  }

  void _go(_Dest d) {
    _setPollingOwner(d);
    setState(() => _dest = d);
  }

  /// App-wide shortcuts (listed in Settings). Ignored while typing or with
  /// a dialog open.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null &&
        (focused.widget is EditableText ||
            focused.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }
    final kb = HardwareKeyboard.instance;
    final ctrl = kb.isControlPressed || kb.isMetaPressed;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.f5 || (ctrl && k == LogicalKeyboardKey.keyR)) {
      _refreshCurrent();
      return true;
    }
    if (!ctrl) return false;
    if (k == LogicalKeyboardKey.keyP &&
        (_dest == _Dest.live || _dest == _Dest.dashboard)) {
      final live = widget.live;
      live.polling ? live.stop() : live.start();
      return true;
    }
    if (k == LogicalKeyboardKey.keyE) {
      exportReport(context, widget.diagnostics, widget.controller);
      return true;
    }
    if (k == LogicalKeyboardKey.comma) {
      _go(_Dest.settings);
      return true;
    }
    final digit = int.tryParse(e.character ?? '') ??
        (k.keyLabel.length == 1 ? int.tryParse(k.keyLabel) : null);
    if (digit != null &&
        digit >= 1 &&
        digit <= _Dest.values.length &&
        digit <= 9) {
      _go(_Dest.values[digit - 1]);
      return true;
    }
    return false;
  }

  void _refreshCurrent() {
    final d = widget.diagnostics;
    switch (_dest) {
      case _Dest.status:
        d.refreshOverview();
      case _Dest.codes:
        d.refreshDtcs();
      case _Dest.readiness:
        d.refreshStatus();
      case _Dest.vehicle:
        d.refreshInfo();
      case _Dest.logs:
        widget.recordings.refresh();
      default:
        break;
    }
  }

  Future<void> _more() async {
    final picked = await showModalBottomSheet<_Dest>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final d in _Dest.values.where((d) => !_phoneMain.contains(d)))
              ListTile(
                leading: Icon(d == _dest ? d.selected : d.icon),
                title: Text(d.label),
                selected: d == _dest,
                onTap: () => Navigator.pop(context, d),
              ),
          ],
        ),
      ),
    );
    if (picked != null) _go(picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final diag = widget.diagnostics;
    void toConnection() => _go(_Dest.connection);

    final pages = <_Dest, Widget>{
      _Dest.status: StatusPage(
        diag: diag,
        onExportReport: () => exportReport(context, diag, c),
        onGoToConnection: toConnection,
        onOpenCodes: () => _go(_Dest.codes),
        onOpenReadiness: () => _go(_Dest.readiness),
      ),
      _Dest.codes: CodesPage(
        diag: diag,
        onGoToConnection: toConnection,
        onExportReport: () => exportReport(context, diag, c),
      ),
      _Dest.dashboard: DashboardPage(
        dash: widget.dashboard,
        recordings: widget.recordings,
        active: _dest == _Dest.dashboard,
        onGoToConnection: toConnection,
      ),
      _Dest.readiness:
          ReadinessPage(diag: diag, onGoToConnection: toConnection),
      _Dest.live: LivePage(
          live: widget.live,
          recordings: widget.recordings,
          onGoToConnection: toConnection),
      _Dest.logs: LogsPage(
        recordings: widget.recordings,
        active: _dest == _Dest.logs,
        onReplayStarted: () => _go(_Dest.dashboard),
      ),
      _Dest.vehicle: VehiclePage(diag: diag, onGoToConnection: toConnection),
      _Dest.connection: ConnectionPage(controller: c),
      _Dest.terminal: TerminalPage(controller: c),
      _Dest.settings: SettingsPage(
          settings: widget.settings,
          theme: widget.theme,
          connection: c,
          calculated: widget.calculated),
    };
    final index = _Dest.values.indexOf(_dest);
    final wide = MediaQuery.sizeOf(context).width >= 720;

    final body = IndexedStack(
      index: index,
      children: [for (final d in _Dest.values) pages[d]!],
    );
    final appBar = AppBar(
      title: Text(_dest.label),
      actions: [
        StatusChip(controller: c),
        const SizedBox(width: 4),
        _ThemeMenu(theme: widget.theme),
        const SizedBox(width: 8),
      ],
    );

    if (wide) {
      return Scaffold(
        appBar: appBar,
        body: Row(
          children: [
            // Scrolls when the window is too short for all destinations.
            LayoutBuilder(
              builder: (context, c) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: c.maxHeight),
                  child: IntrinsicHeight(
                    child: NavigationRail(
                      selectedIndex: index,
                      onDestinationSelected: (i) => _go(_Dest.values[i]),
                      labelType: NavigationRailLabelType.all,
                      destinations: [
                        for (final d in _Dest.values)
                          NavigationRailDestination(
                            icon: Icon(d.icon),
                            selectedIcon: Icon(d.selected),
                            label: Text(d.label),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }

    final phoneIndex = _phoneMain.indexOf(_dest);
    return Scaffold(
      appBar: appBar,
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: phoneIndex < 0 ? _phoneMain.length : phoneIndex,
        onDestinationSelected: (i) =>
            i < _phoneMain.length ? _go(_phoneMain[i]) : _more(),
        destinations: [
          for (final d in _phoneMain)
            NavigationDestination(
                icon: Icon(d.icon),
                selectedIcon: Icon(d.selected),
                label: d.label),
          const NavigationDestination(
              icon: Icon(Icons.more_horiz), label: 'More'),
        ],
      ),
    );
  }
}

class _ThemeMenu extends StatelessWidget {
  const _ThemeMenu({required this.theme});
  final ThemeController theme;

  static IconData _icon(ThemeMode m) => switch (m) {
        ThemeMode.light => Icons.light_mode_outlined,
        ThemeMode.dark => Icons.dark_mode_outlined,
        ThemeMode.system => Icons.brightness_auto_outlined,
      };

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ThemeMode>(
      tooltip: 'Theme',
      icon: Icon(_icon(theme.mode)),
      onSelected: theme.set,
      itemBuilder: (_) => [
        for (final (m, label) in const [
          (ThemeMode.light, 'Light'),
          (ThemeMode.dark, 'Dark'),
          (ThemeMode.system, 'Follow system'),
        ])
          CheckedPopupMenuItem(
            value: m,
            checked: theme.mode == m,
            child: Row(children: [
              Icon(_icon(m), size: 20),
              const SizedBox(width: 12),
              Text(label)
            ]),
          ),
      ],
    );
  }
}
