import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

/// Small line chart of the last [window] seconds of one PID.
class Sparkline extends StatelessWidget {
  const Sparkline({
    super.key,
    required this.series,
    required this.now,
    required this.version,
    this.window = 60,
    this.color,
    this.height = 48,
  });

  final PidSeries? series;
  final double now;

  /// Store version; repaint only when it changes.
  final int version;
  final double window;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      height: height,
      child: CustomPaint(
        size: Size.infinite,
        painter: _SparklinePainter(series, now, window, c, version),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter(this.series, this.now, this.window, this.color, this.version);

  final PidSeries? series;
  final double now;
  final double window;
  final Color color;
  final int version;

  @override
  void paint(Canvas canvas, Size size) {
    final s = series;
    if (s == null || s.isEmpty || size.width <= 0) return;
    final from = now - window;
    final start = math.max(0, s.lowerBound(from) - 1);
    if (start >= s.length) return;

    var lo = double.infinity;
    var hi = double.negativeInfinity;
    for (var i = start; i < s.length; i++) {
      final v = s.valueAt(i);
      lo = math.min(lo, v);
      hi = math.max(hi, v);
    }
    if (hi - lo < 1e-9) {
      hi += 1;
      lo -= 1;
    }
    final pad = (hi - lo) * 0.1;
    lo -= pad;
    hi += pad;

    double x(double t) => (t - from) / window * size.width;
    double y(double v) => size.height - (v - lo) / (hi - lo) * size.height;

    // Decimate to min/max per pixel column so long windows stay cheap.
    final path = Path();
    var first = true;
    var col = -1;
    var colMin = 0.0, colMax = 0.0, colLast = 0.0;
    void flush() {
      if (col < 0) return;
      final px = col.toDouble();
      if (first) {
        path.moveTo(px, y(colMin));
        first = false;
      } else {
        path.lineTo(px, y(colMin));
      }
      if (colMax != colMin) path.lineTo(px, y(colMax));
      path.lineTo(px, y(colLast));
    }

    for (var i = start; i < s.length; i++) {
      final px = x(s.timeAt(i)).clamp(0.0, size.width).floor();
      final v = s.valueAt(i);
      if (px != col) {
        flush();
        col = px;
        colMin = colMax = colLast = v;
      } else {
        colMin = math.min(colMin, v);
        colMax = math.max(colMax, v);
        colLast = v;
      }
    }
    flush();

    final fill = Path.from(path)
      ..lineTo(x(s.latestTime!).clamp(0.0, size.width), size.height)
      ..lineTo(x(math.max(from, s.timeAt(start))), size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.25), color.withValues(alpha: 0.0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      old.version != version || old.now != now || old.color != color || !identical(old.series, series);
}
