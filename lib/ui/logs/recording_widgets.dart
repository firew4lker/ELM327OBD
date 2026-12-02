import 'package:material_ui/material_ui.dart';

import '../../state/live_controller.dart';
import '../../state/recordings_controller.dart';
import '../common/status_colors.dart';

String formatDuration(double seconds) {
  final s = seconds.round();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

String formatBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
}

/// Record / stop-recording control for the Live and Dashboard toolbars.
class RecordButton extends StatelessWidget {
  const RecordButton({super.key, required this.recordings});
  final RecordingsController recordings;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([recordings, recordings.live]),
      builder: (context, _) {
        final critical = StatusColors.of(context).critical;
        final w = recordings.writer;
        if (w != null) {
          return Tooltip(
            message: 'Recording to ${w.file.path}. Tap to stop.',
            child: ActionChip(
              avatar: Icon(Icons.fiber_manual_record, color: critical, size: 18),
              label: Text('REC ${formatDuration(DateTime.now().difference(w.startedAt).inMilliseconds / 1000)}'
                  ' · ${w.samples} values'),
              onPressed: recordings.stopRecording,
            ),
          );
        }
        final live = recordings.live;
        final enabled = live.connected && !live.replaying;
        return IconButton(
          tooltip: live.replaying
              ? 'Exit the replay to record'
              : (live.connected ? 'Record live data to a file' : 'Connect to record'),
          onPressed: enabled
              ? () async {
                  final err = await recordings.startRecording();
                  if (err != null && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                  }
                }
              : null,
          icon: Icon(Icons.fiber_manual_record_outlined, color: enabled ? critical : null),
        );
      },
    );
  }
}

/// Play / pause / scrub / speed / exit, shown while a recording is replayed.
class ReplayBar extends StatelessWidget {
  const ReplayBar({super.key, required this.live});
  final LiveController live;

  static const speeds = [0.5, 1.0, 2.0, 4.0, 8.0];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: live,
      builder: (context, _) {
        final p = live.player;
        if (p == null) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        final dur = p.recording.duration;
        return Material(
          color: scheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(
              children: [
                IconButton(
                  tooltip: p.playing ? 'Pause' : 'Play',
                  onPressed: p.playing ? p.pause : p.play,
                  icon: Icon(p.playing ? Icons.pause : Icons.play_arrow),
                ),
                Text(formatDuration(p.position),
                    style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                Expanded(
                  child: Slider(
                    value: p.position.clamp(0, dur).toDouble(),
                    max: dur <= 0 ? 1 : dur,
                    onChanged: (v) => p.seek(v),
                  ),
                ),
                Text(formatDuration(dur)),
                const SizedBox(width: 4),
                PopupMenuButton<double>(
                  tooltip: 'Playback speed',
                  onSelected: (v) {
                    p.speed = v;
                    p.onChanged?.call();
                  },
                  itemBuilder: (_) => [
                    for (final s in speeds)
                      CheckedPopupMenuItem(value: s, checked: s == p.speed, child: Text('${_fmt(s)}×')),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text('${_fmt(p.speed)}×', style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ),
                Tooltip(
                  message: 'Replaying ${live.replayName}',
                  child: TextButton.icon(
                    onPressed: live.stopReplay,
                    icon: const Icon(Icons.close),
                    label: const Text('Exit replay'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static String _fmt(double s) => s == s.roundToDouble() ? s.round().toString() : s.toString();
}
