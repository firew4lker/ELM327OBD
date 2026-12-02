import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

import '../../state/live_controller.dart';
import '../../state/units.dart';
import '../../state/recordings_controller.dart';
import '../logs/recording_widgets.dart';
import '../common/page_frame.dart';
import 'sparkline.dart';

/// Live values of the watched PIDs with sparklines and polling statistics.
class LivePage extends StatelessWidget {
  const LivePage({super.key, required this.live, this.recordings, this.onGoToConnection});

  final LiveController live;
  final RecordingsController? recordings;
  final VoidCallback? onGoToConnection;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: live,
      builder: (context, _) {
        if (!live.available) {
          return NotConnectedView(onGoToConnection: onGoToConnection);
        }
        final now = live.store.now;
        final stats = live.stats;
        final shown = [
          for (final pid in live.watched.keys)
            if (live.supported.isEmpty || live.supported.contains(pid)) pid,
        ];
        final hidden = live.watched.length - shown.length;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (live.replaying)
                  const SizedBox.shrink()
                else if (live.polling)
                  FilledButton.icon(
                    onPressed: live.stop,
                    icon: const Icon(Icons.stop),
                    label: const Text('Stop'),
                  )
                else
                  FilledButton.icon(
                    onPressed: shown.isEmpty ? null : live.start,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Start'),
                  ),
                if (recordings != null) RecordButton(recordings: recordings!),
                OutlinedButton.icon(
                  onPressed: () => _pickPids(context),
                  icon: const Icon(Icons.playlist_add),
                  label: const Text('Choose PIDs'),
                ),
                IconButton(
                  tooltip: 'Clear recorded data',
                  onPressed: live.clearData,
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
                if (live.polling || stats.requestsPerSecond > 0)
                  _StatsChip(stats: stats),
              ],
            ),
            if (live.lastError != null) ...[
              const SizedBox(height: 12),
              ErrorBanner(message: 'Polling stopped: ${live.lastError}'),
            ],
            if (!stats.batching || !stats.responseHint) ...[
              const SizedBox(height: 8),
              Text(
                [
                  if (!stats.batching)
                    'The vehicle rejects multi-PID requests, so PIDs are polled one by one.',
                  if (!stats.responseHint)
                    'The adapter rejects the response-count hint, so each request is slower.',
                ].join(' '),
                style: TextStyle(color: Theme.of(context).colorScheme.outline),
              ),
            ],
            if (hidden > 0) ...[
              const SizedBox(height: 8),
              Text(
                '$hidden watched PID${hidden == 1 ? ' is' : 's are'} not supported by this vehicle and hidden.',
                style: TextStyle(color: Theme.of(context).colorScheme.outline),
              ),
            ],
            const SizedBox(height: 12),
            if (shown.isEmpty)
              const Text(
                  'No PIDs selected. Use "Choose PIDs" to pick what to watch.')
            else
              LayoutBuilder(builder: (context, c) {
                const minTile = 300.0;
                final columns = (c.maxWidth / minTile).floor().clamp(1, 4);
                final tileWidth = (c.maxWidth - (columns - 1) * 12) / columns;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final pid in shown)
                      SizedBox(
                        width: tileWidth,
                        child: _PidTile(
                            live: live, pid: pid, now: now, stats: stats),
                      ),
                  ],
                );
              }),
          ],
        );
      },
    );
  }

  Future<void> _pickPids(BuildContext context) async {
    final result = await showDialog<Set<int>>(
      context: context,
      builder: (_) => _PidPickerDialog(
          selected: live.watched.keys.toSet(), supported: live.supported),
    );
    if (result != null) live.setWatched(result);
  }
}

class _StatsChip extends StatelessWidget {
  const _StatsChip({required this.stats});
  final PollerStats stats;

  @override
  Widget build(BuildContext context) {
    final text = '${stats.requestsPerSecond.toStringAsFixed(1)} req/s · '
        '${stats.samplesPerSecond.toStringAsFixed(0)} values/s · '
        'RTT ${stats.averageRoundTrip.inMilliseconds} ms'
        '${stats.timeouts > 0 ? ' · ${stats.timeouts} timeouts' : ''}';
    return Chip(avatar: const Icon(Icons.speed, size: 18), label: Text(text));
  }
}

class _PidTile extends StatelessWidget {
  const _PidTile(
      {required this.live,
      required this.pid,
      required this.now,
      required this.stats});

  final LiveController live;
  final int pid;
  final double now;
  final PollerStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final def = pidDefOf(pid)!;
    final series = live.store[pid];
    final value = series?.latestValue;
    final st = series?.statsSince(now - 60);
    final hz = series == null ? 0.0 : series.rateHz(now);
    final unavailable = stats.unavailable.contains(pid);
    final priority = live.watched[pid] ?? PollPriority.normal;
    String fmt(double v) => units.number(def, v);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(def.name,
                      style: theme.textTheme.titleSmall,
                      overflow: TextOverflow.ellipsis),
                ),
                PopupMenuButton<Object>(
                  tooltip: 'Options',
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (v) {
                    if (v is PollPriority) live.setPriority(pid, v);
                    if (v == 'remove') live.remove(pid);
                    if (v == 'retry') live.retry(pid);
                  },
                  itemBuilder: (_) => [
                    for (final p in PollPriority.values)
                      CheckedPopupMenuItem(
                          value: p,
                          checked: p == priority,
                          child: Text('${p.label} priority')),
                    const PopupMenuDivider(),
                    if (unavailable)
                      const PopupMenuItem(
                          value: 'retry', child: Text('Try again')),
                    const PopupMenuItem(value: 'remove', child: Text('Remove')),
                  ],
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value == null ? '—' : fmt(value),
                  style: theme.textTheme.headlineMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()]),
                ),
                const SizedBox(width: 6),
                Text(
                  units.unitOf(def),
                    style: theme.textTheme.titleMedium
                        ?.copyWith(color: theme.colorScheme.outline)),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Sparkline(
                  series: series, now: now, version: live.store.version),
            ),
            const SizedBox(height: 6),
            Text(
              unavailable
                  ? 'No answer from the vehicle; polling paused for this PID.'
                  : [
                      if (st != null)
                        'min ${fmt(st.min)} · avg ${fmt(st.mean)} · max ${fmt(st.max)}',
                      '${hz.toStringAsFixed(1)} Hz',
                      priority.label,
                    ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: unavailable
                    ? theme.colorScheme.error
                    : theme.colorScheme.outline,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PidPickerDialog extends StatefulWidget {
  const _PidPickerDialog({required this.selected, required this.supported});
  final Set<int> selected;
  final Set<int> supported;

  @override
  State<_PidPickerDialog> createState() => _PidPickerDialogState();
}

class _PidPickerDialogState extends State<_PidPickerDialog> {
  late final Set<int> _selected = {...widget.selected};
  String _query = '';
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    final candidates = chartablePids.where((p) {
      if (!p.isNumeric) return false;
      if (!_showAll &&
          widget.supported.isNotEmpty &&
          !widget.supported.contains(p.pid)) {
        return false;
      }
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return p.name.toLowerCase().contains(q) ||
          p.hex.toLowerCase().contains(q);
    }).toList();

    return AlertDialog(
      title: const Text('Choose PIDs'),
      content: SizedBox(
        width: 520,
        height: 520,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), hintText: 'Search'),
              onChanged: (v) => setState(() => _query = v),
            ),
            if (widget.supported.isNotEmpty)
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Show PIDs this vehicle does not support'),
                value: _showAll,
                onChanged: (v) => setState(() => _showAll = v),
              ),
            Expanded(
              child: ListView(
                children: [
                  for (final group in PidGroup.values)
                    if (candidates.any((p) => p.group == group)) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
                        child: Text(
                          group.name[0].toUpperCase() + group.name.substring(1),
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(color: outline),
                        ),
                      ),
                      for (final p in candidates.where((p) => p.group == group))
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: _selected.contains(p.pid),
                          title: Text(p.name),
                          subtitle: Text(
                            '01${p.hex}${p.unit.isEmpty ? '' : ' · ${p.unit}'}'
                            '${widget.supported.isNotEmpty && !widget.supported.contains(p.pid) ? ' · not supported' : ''}',
                          ),
                          onChanged: (v) => setState(() => v!
                              ? _selected.add(p.pid)
                              : _selected.remove(p.pid)),
                        ),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        Text('${_selected.length} selected', style: TextStyle(color: outline)),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _selected),
            child: const Text('Done')),
      ],
    );
  }
}
