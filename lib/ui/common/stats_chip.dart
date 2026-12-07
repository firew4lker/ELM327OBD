import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

/// Polling rate chip. Its width stays put while the numbers change: digits
/// are fixed-width and room is reserved for typical maximum values, so the
/// toolbar doesn't jump on every update.
class PollStatsChip extends StatelessWidget {
  const PollStatsChip({super.key, required this.stats, this.detailed = false});

  final PollerStats stats;

  /// Also show the round-trip time and timeouts (Live page).
  final bool detailed;

  @override
  Widget build(BuildContext context) {
    String fmt(String reqs, String values, String rtt, String timeouts) =>
        '$reqs req/s · $values values/s'
        '${detailed ? ' · RTT $rtt ms' : ''}'
        '${timeouts.isNotEmpty ? ' · $timeouts timeouts' : ''}';

    final timeouts = detailed && stats.timeouts > 0 ? '${stats.timeouts}' : '';
    final text = fmt(
      stats.requestsPerSecond.toStringAsFixed(1),
      stats.samplesPerSecond.toStringAsFixed(0),
      '${stats.averageRoundTrip.inMilliseconds}',
      timeouts,
    );
    // Widest usual values: 88.8 req/s, 888 values/s, 8888 ms, 888 timeouts.
    final reserve = fmt('88.8', '888', '8888', timeouts.isEmpty ? '' : '888');

    const style = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
    return Chip(
      avatar: const Icon(Icons.speed, size: 18),
      // Builder: measure with the chip's own label style.
      label: Builder(builder: (context) {
        final ts = DefaultTextStyle.of(context).style.merge(style);
        final painter = TextPainter(
          text: TextSpan(text: reserve, style: ts),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final minWidth = painter.width;
        painter.dispose();
        return ConstrainedBox(
          constraints: BoxConstraints(minWidth: minWidth.ceilToDouble()),
          child: Text(text, style: style, maxLines: 1),
        );
      }),
    );
  }
}
