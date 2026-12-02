import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'chart_painter.dart' show formatTick, niceTicks;

/// A 240° dial: track, red warning zones, value arc, ticks, needle, peak
/// marker and the value in the middle. All numbers are in display units.
class GaugePainter extends CustomPainter {
  GaugePainter({
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.decimals,
    required this.color,
    required this.trackColor,
    required this.textColor,
    required this.mutedColor,
    required this.criticalColor,
    this.peak,
    this.warnAbove,
    this.warnBelow,
  });

  final double? value;
  final double min;
  final double max;
  final String unit;
  final int decimals;
  final Color color;
  final Color trackColor;
  final Color textColor;
  final Color mutedColor;
  final Color criticalColor;
  final double? peak;
  final double? warnAbove;
  final double? warnBelow;

  static const _start = 150 * math.pi / 180;
  static const _sweep = 240 * math.pi / 180;

  double _frac(double v) => ((v - min) / (max - min)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 40 || size.height < 40 || !(max > min)) return;
    // The arc's bounding box is about 1 : 0.83 (w : h); fit it.
    final r = math.min(size.width / 2.2, size.height / 1.9);
    final center = Offset(size.width / 2, size.height / 2 + r * 0.12);
    final stroke = r * 0.13;
    final rect = Rect.fromCircle(center: center, radius: r);

    Paint arc(Color c, {double? width}) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = width ?? stroke
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(rect, _start, _sweep, false, arc(trackColor));

    // Warning zones under the value arc, slightly thinner.
    final zone = arc(criticalColor.withValues(alpha: 0.55), width: stroke * 0.55);
    if (warnAbove != null && warnAbove! < max) {
      final f = _frac(warnAbove!);
      canvas.drawArc(rect, _start + f * _sweep, (1 - f) * _sweep, false, zone);
    }
    if (warnBelow != null && warnBelow! > min) {
      canvas.drawArc(rect, _start, _frac(warnBelow!) * _sweep, false, zone);
    }

    final v = value;
    final alarm = v != null &&
        ((warnAbove != null && v > warnAbove!) || (warnBelow != null && v < warnBelow!));
    if (v != null) {
      canvas.drawArc(rect, _start, _frac(v) * _sweep, false, arc(alarm ? criticalColor : color));
    }

    // Ticks and labels.
    final t = niceTicks(min, max, target: r > 90 ? 6 : 4);
    final tickPaint = Paint()
      ..color = mutedColor
      ..strokeWidth = math.max(1, r * 0.012);
    final labelSize = (r * 0.11).clamp(9.0, 15.0);
    for (final tick in t.ticks) {
      if (tick < min - 1e-9 || tick > max + 1e-9) continue;
      final a = _start + _frac(tick) * _sweep;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(center + dir * (r - stroke * 0.5 - r * 0.03), center + dir * (r - stroke * 0.5 - r * 0.08), tickPaint);
      _text(canvas, formatTick(tick, t.step), center + dir * (r - stroke * 0.5 - r * 0.25),
          TextStyle(color: mutedColor, fontSize: labelSize, fontFeatures: const [FontFeature.tabularFigures()]));
    }

    // Peak marker: a short line across the arc.
    if (peak != null) {
      final a = _start + _frac(peak!) * _sweep;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(center + dir * (r - stroke * 0.75), center + dir * (r + stroke * 0.75), Paint()
        ..color = textColor
        ..strokeWidth = math.max(2, r * 0.02));
    }

    // Needle.
    if (v != null) {
      final a = _start + _frac(v) * _sweep;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(center, center + dir * (r - stroke * 1.1), Paint()
        ..color = textColor
        ..strokeWidth = math.max(2, r * 0.035)
        ..strokeCap = StrokeCap.round);
    }
    canvas.drawCircle(center, r * 0.07, Paint()..color = textColor);

    // Value and unit below the hub.
    final text = v == null ? '—' : v.toStringAsFixed(decimals);
    _text(canvas, text, center + Offset(0, r * 0.42),
        TextStyle(
          color: alarm ? criticalColor : textColor,
          fontSize: (r * 0.3).clamp(14.0, 64.0),
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ));
    if (unit.isNotEmpty) {
      _text(canvas, unit, center + Offset(0, r * 0.68), TextStyle(color: mutedColor, fontSize: (r * 0.13).clamp(10.0, 22.0)));
    }
  }

  static void _text(Canvas canvas, String s, Offset c, TextStyle style) {
    final tp = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(GaugePainter o) =>
      o.value != value ||
      o.min != min ||
      o.max != max ||
      o.peak != peak ||
      o.color != color ||
      o.textColor != textColor ||
      o.warnAbove != warnAbove ||
      o.warnBelow != warnBelow ||
      o.unit != unit;
}
