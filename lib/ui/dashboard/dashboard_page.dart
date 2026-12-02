import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/dashboard_controller.dart';
import '../../state/dashboard_model.dart';
import '../../state/recordings_controller.dart';
import '../logs/recording_widgets.dart';
import 'chart_card.dart';
import 'chart_config_dialog.dart';

/// Grid of up to 12 multi-PID charts. Double-click a chart for full screen,
/// double-click or Esc to go back.
class DashboardPage extends StatefulWidget {
  const DashboardPage(
      {super.key,
      required this.dash,
    this.recordings,
      this.active = true,
      this.onGoToConnection});

  final DashboardController dash;
  final RecordingsController? recordings;

  /// True while this page is the one on screen; keyboard shortcuts only
  /// work then.
  final bool active;
  final VoidCallback? onGoToConnection;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  DashboardController get dash => widget.dash;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  Future<void> _edit(int slot) async {
    final result = await showChartConfigDialog(
      context,
      initial: dash.layout.slots[slot],
      supported: dash.live.supported,
    );
    if (result != null) dash.setChart(slot, result);
  }

  /// Esc: leave full screen. Space: freeze/resume. 1-9: full screen chart n.
  /// Ignored while a dialog is open or a text field has focus.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || !widget.active || !mounted) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null &&
        (focused.widget is EditableText ||
            focused.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isMetaPressed || kb.isAltPressed) return false; // app shortcuts
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape && dash.maximized != null) {
      dash.restore();
      return true;
    }
    if (k == LogicalKeyboardKey.space) {
      dash.togglePause();
      return true;
    }
    final digit = int.tryParse(e.character ?? '');
    if (digit != null && digit >= 1 && digit <= 9) {
      final slot = digit - 1;
      if (slot < dash.layout.visibleSlots && dash.layout.slots[slot] != null) {
        dash.toggleMaximized(slot);
      }
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([dash, dash.live]),
      builder: (context, _) => PopScope(
        // Android Back (like Esc) leaves a full-screen chart first.
        canPop: dash.maximized == null || !widget.active,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) dash.restore();
        },
        child: _body(context),
      ),
    );
  }

  Widget _body(BuildContext context) {
    return Builder(
      builder: (context) {
        final narrow = MediaQuery.sizeOf(context).width < 600;
        return Column(
          children: [
            ReplayBar(live: dash.live),
            _Toolbar(dash: dash, recordings: widget.recordings, onGoToConnection: widget.onGoToConnection),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOut,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: ScaleTransition(
                        scale: Tween(begin: 0.97, end: 1.0).animate(a),
                        child: child),
                  ),
                  child: dash.maximized != null
                      ? KeyedSubtree(
                          key: ValueKey('max-${dash.maximized}'),
                          child: ChartCard(
                              dash: dash,
                              slot: dash.maximized!,
                              onEdit: () => _edit(dash.maximized!)),
                        )
                      : KeyedSubtree(
                          key: const ValueKey('grid'),
                          child: narrow ? _list() : _grid(),
                        ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _slot(int i, {bool compact = false}) {
    final chart = dash.layout.slots[i];
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) => d.data != i,
      onAcceptWithDetails: (d) => dash.swap(d.data, i),
      builder: (context, candidate, _) {
        final highlight = candidate.isNotEmpty;
        final child = chart == null
            ? _EmptySlot(onAdd: () => _edit(i), index: i)
            : ChartCard(
                dash: dash,
                slot: i,
                onEdit: () => _edit(i),
                compactLegend: compact);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: highlight
                  ? Theme.of(context).colorScheme.primary
                  : Colors.transparent,
              width: 2,
            ),
          ),
          child: child,
        );
      },
    );
  }

  Widget _grid() {
    final l = dash.layout;
    final compact = l.columns >= 3;
    return Column(
      children: [
        for (var r = 0; r < l.rows; r++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: r == 0 ? 0 : 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var c = 0; c < l.columns; c++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: c == 0 ? 0 : 8),
                        child: _slot(r * l.columns + c, compact: compact),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// Phones: one column, fixed-height charts, scrolls.
  Widget _list() {
    final l = dash.layout;
    return ListView(
      children: [
        for (var i = 0; i < l.visibleSlots; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SizedBox(
                height: l.slots[i] == null ? 72 : 250, child: _slot(i)),
          ),
      ],
    );
  }
}

class _EmptySlot extends StatelessWidget {
  const _EmptySlot({required this.onAdd, required this.index});
  final VoidCallback onAdd;
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Center(
        child: TextButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_chart),
          label: Text('Add chart ${index + 1}'),
        ),
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.dash, this.recordings, this.onGoToConnection});
  final DashboardController dash;
  final RecordingsController? recordings;
  final VoidCallback? onGoToConnection;

  Future<String?> _askName(BuildContext context, String title, String initial) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (v) => Navigator.pop(context, v.trim()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _layoutAction(BuildContext context, String action) async {
    switch (action) {
      case 'new':
        final name = await _askName(
            context, 'New layout', 'Layout ${dash.layouts.length + 1}');
        if (name != null && name.isNotEmpty) dash.newLayout(name);
      case 'dup':
        final name = await _askName(
            context, 'Duplicate layout', '${dash.layout.name} copy');
        if (name != null && name.isNotEmpty) dash.duplicateLayout(name);
      case 'rename':
        final name = await _askName(context, 'Rename layout', dash.layout.name);
        if (name != null && name.isNotEmpty) dash.renameLayout(name);
      case 'delete':
        if (!context.mounted) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Delete "${dash.layout.name}"?'),
            content: const Text(
                'Its charts are removed. Recorded data is not affected.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Delete')),
            ],
          ),
        );
        if (ok == true) dash.deleteLayout();
      case 'presets':
        dash.restorePresets();
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = dash.live;
    final stats = live.stats;
    final scheme = Theme.of(context).colorScheme;
    final l = dash.layout;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (live.replaying)
            const SizedBox.shrink()
          else if (!live.available)
            ActionChip(
              avatar: Icon(Icons.link_off, size: 18, color: scheme.outline),
              label: const Text('Not connected'),
              onPressed: onGoToConnection,
            )
          else if (live.polling)
            FilledButton.icon(
                onPressed: live.stop,
                icon: const Icon(Icons.stop),
                label: const Text('Stop'))
          else
            FilledButton.icon(
              onPressed: l.pids.isEmpty ? null : live.start,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Start'),
            ),
          if (recordings != null) RecordButton(recordings: recordings!),
          IconButton.outlined(
            tooltip: dash.paused
                ? 'Back to live view (Space)'
                : 'Freeze view (Space). Data keeps recording.',
            isSelected: dash.paused,
            onPressed: dash.togglePause,
            icon: const Icon(Icons.pause),
            selectedIcon: const Icon(Icons.play_arrow),
          ),
          IconButton(
            tooltip: dash.syncCursor
                ? 'Cursors synced across charts'
                : 'Cursor on the hovered chart only',
            isSelected: dash.syncCursor,
            onPressed: dash.toggleSyncCursor,
            icon: const Icon(Icons.link),
            selectedIcon: Icon(Icons.link, color: scheme.primary),
          ),
          // Layout picker.
          PopupMenuButton<int>(
            tooltip: 'Choose layout',
            onSelected: dash.selectLayout,
            itemBuilder: (_) => [
              for (var i = 0; i < dash.layouts.length; i++)
                CheckedPopupMenuItem(
                    value: i,
                    checked: i == dash.currentIndex,
                    child: Text(dash.layouts[i].name)),
            ],
            child: Chip(
              avatar: const Icon(Icons.dashboard_outlined, size: 18),
              label: Text(l.name),
              deleteIcon: const Icon(Icons.arrow_drop_down),
              onDeleted: null,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Layout actions',
            icon: const Icon(Icons.more_horiz),
            onSelected: (a) => _layoutAction(context, a),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'new', child: Text('New layout…')),
              const PopupMenuItem(
                  value: 'dup', child: Text('Duplicate layout…')),
              const PopupMenuItem(value: 'rename', child: Text('Rename…')),
              PopupMenuItem(
                  value: 'delete',
                  enabled: dash.layouts.length > 1,
                  child: const Text('Delete layout')),
              const PopupMenuDivider(),
              const PopupMenuItem(
                  value: 'presets', child: Text('Add built-in layouts')),
            ],
          ),
          // Grid size.
          PopupMenuButton<(int, int)>(
            tooltip: 'Grid size',
            onSelected: (g) => dash.setGrid(g.$1, g.$2),
            itemBuilder: (_) => [
              for (final g in gridSizes)
                CheckedPopupMenuItem(
                  value: g,
                  checked: g.$1 == l.columns && g.$2 == l.rows,
                  child: Text(
                      '${g.$1} × ${g.$2}  (${g.$1 * g.$2} chart${g.$1 * g.$2 == 1 ? '' : 's'})'),
                ),
            ],
            child: Chip(
              avatar: const Icon(Icons.grid_view, size: 18),
              label: Text('${l.columns} × ${l.rows}'),
            ),
          ),
          if (live.polling)
            Chip(
              avatar: const Icon(Icons.speed, size: 18),
              label:
                  Text('${stats.requestsPerSecond.toStringAsFixed(1)} req/s · '
                      '${stats.samplesPerSecond.toStringAsFixed(0)} values/s'),
            ),
          if (dash.paused)
            Text('View frozen: drag a chart to scroll back, Space to resume',
                style: TextStyle(color: scheme.outline)),
        ],
      ),
    );
  }
}
