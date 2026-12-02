import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

import '../../platform/file_actions.dart';
import '../../state/recordings_controller.dart';
import '../common/status_colors.dart';
import 'recording_widgets.dart';

/// Recordings: record, list, replay, share, delete.
class LogsPage extends StatefulWidget {
  const LogsPage({super.key, required this.recordings, this.active = true, this.onReplayStarted});

  final RecordingsController recordings;

  /// True while the page is on screen; the folder is re-read when it opens.
  final bool active;

  /// Called after a replay starts (the shell then shows the Dashboard).
  final VoidCallback? onReplayStarted;

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  RecordingsController get r => widget.recordings;

  @override
  void initState() {
    super.initState();
    if (widget.active) _refreshSoon();
  }

  @override
  void didUpdateWidget(LogsPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _refreshSoon();
  }

  // Not during build: refresh() notifies listeners straight away.
  void _refreshSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) r.refresh();
      });

  void _snack(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _replay(RecordingEntry e) async {
    final err = await r.replay(e);
    if (err != null) {
      _snack(err);
    } else {
      widget.onReplayStarted?.call();
    }
  }

  Future<void> _delete(RecordingEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete recording?'),
        content: Text('${e.name} will be permanently deleted from this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await r.delete(e);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([r, r.live]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final outline = theme.colorScheme.outline;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _recordCard(context),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(child: Text('Recordings', style: theme.textTheme.titleMedium)),
                        IconButton(tooltip: 'Refresh', onPressed: r.refresh, icon: const Icon(Icons.refresh)),
                        if (isDesktop)
                          IconButton(
                            tooltip: 'Open the recordings folder',
                            onPressed: r.openFolder,
                            icon: const Icon(Icons.folder_open),
                          ),
                      ],
                    ),
                    if (r.folder != null)
                      Text(r.folder!.path, style: theme.textTheme.bodySmall?.copyWith(color: outline)),
                    const SizedBox(height: 8),
                    if (r.loading && r.entries.isEmpty) const LinearProgressIndicator(),
                    if (!r.loading && r.entries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'No recordings yet. Connect, then press Record here or the red dot on the Dashboard.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: outline),
                        ),
                      ),
                    for (final e in r.entries) _entryTile(context, e),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _recordCard(BuildContext context) {
    final sc = StatusColors.of(context);
    final w = r.writer;
    final live = r.live;
    if (w != null) {
      final secs = DateTime.now().difference(w.startedAt).inMilliseconds / 1000;
      return Card(
        child: ListTile(
          leading: Icon(Icons.fiber_manual_record, color: sc.critical),
          title: Text('Recording · ${formatDuration(secs)}'),
          subtitle: Text('${w.samples} values · ${formatBytes(w.bytes)} written · ${w.file.uri.pathSegments.last}'),
          trailing: FilledButton.icon(
            onPressed: r.stopRecording,
            icon: const Icon(Icons.stop),
            label: const Text('Stop'),
          ),
        ),
      );
    }
    if (live.replaying) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.replay),
          title: Text('Replaying ${live.replayName}'),
          subtitle: const Text('Open the Dashboard or Live page to watch it.'),
          trailing: OutlinedButton(onPressed: live.stopReplay, child: const Text('Exit replay')),
        ),
      );
    }
    return Card(
      child: ListTile(
        leading: Icon(Icons.fiber_manual_record_outlined, color: sc.critical),
        title: const Text('Record a drive'),
        subtitle: Text(live.connected
            ? 'Saves every value polled on the Dashboard or Live page, about once a second, so a crash '
                'or lost connection loses almost nothing.'
            : 'Connect to a vehicle first.'),
        trailing: FilledButton.icon(
          onPressed: live.connected
              ? () async {
                  final err = await r.startRecording();
                  if (err != null) _snack(err);
                }
              : null,
          icon: const Icon(Icons.fiber_manual_record),
          label: const Text('Record'),
        ),
      ),
    );
  }

  Widget _entryTile(BuildContext context, RecordingEntry e) {
    final outline = Theme.of(context).colorScheme.outline;
    final when = e.started ?? e.modified;
    String two(int v) => v.toString().padLeft(2, '0');
    final title = '${when.year}-${two(when.month)}-${two(when.day)}  ${two(when.hour)}:${two(when.minute)}';
    final details = e.error != null
        ? 'Unreadable: ${e.error}'
        : [
            formatDuration(e.duration),
            '${e.samples} values',
            '${e.pids.length} PIDs',
            formatBytes(e.bytes),
            if (e.vin != null) 'VIN ${e.vin}',
          ].join(' · ');
    final pidNames = e.pids.map((p) => pidDefOf(p)?.name).whereType<String>().take(6).join(', ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            const Icon(Icons.insert_chart_outlined),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  Text(details, style: TextStyle(color: outline)),
                  if (pidNames.isNotEmpty)
                    Text(pidNames, style: TextStyle(color: outline, fontSize: 12), overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            if (e.error == null)
              IconButton(
                tooltip: 'Replay',
                onPressed: () => _replay(e),
                icon: const Icon(Icons.play_circle_outline),
              ),
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (v) {
                switch (v) {
                  case 'share':
                    r.share(e);
                  case 'delete':
                    _delete(e);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'share', child: Text(isDesktop ? 'Show in folder' : 'Share…')),
                const PopupMenuItem(value: 'delete', child: Text('Delete…')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
