import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

import '../../state/dashboard_model.dart';
import '../../state/units.dart';

/// Value of [s] at time [t]: the last sample at or before t, if it is no
/// older than [maxAge] seconds.
double? valueAt(PidSeries? s, double t, {double maxAge = 10}) {
  if (s == null || s.isEmpty) return null;
  final i = s.lowerBound(t);
  int idx;
  if (i < s.length && s.timeAt(i) == t) {
    idx = i;
  } else {
    idx = i - 1;
  }
  if (idx < 0) return null;
  if (t - s.timeAt(idx) > maxAge) return null;
  return s.valueAt(idx);
}

/// "Nice" axis ticks (1, 2, 5 x 10^n) covering [lo, hi].
({double lo, double hi, double step, List<double> ticks}) niceTicks(double lo, double hi, {int target = 4}) {
  // Equal or nearly equal ends (float noise) would give a zero step.
  if (!(hi - lo > (hi.abs() + lo.abs()) * 1e-9)) {
    final pad = lo.abs() * 0.1 + 1;
    lo -= pad;
    hi += pad;
  }
  final rough = (hi - lo) / target;
  final mag = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
  final norm = rough / mag;
  final step = (norm < 1.5 ? 1 : norm < 3 ? 2 : norm < 7 ? 5 : 10) * mag;
  final niceLo = (lo / step).floor() * step;
  final niceHi = (hi / step).ceil() * step;
  final ticks = <double>[];
  for (var v = niceLo; v <= niceHi + step * 0.001; v += step) {
    ticks.add(v);
  }
  return (lo: niceLo, hi: niceHi, step: step, ticks: ticks);
}

String formatTick(double v, double step) {
  final decimals = step >= 1 ? 0 : math.min(4, -(math.log(step) / math.ln10).floor());
  final s = v.toStringAsFixed(decimals);
  return s == '-0' ? '0' : s;
}

/// Plot area inside the chart canvas (room for axis labels; [rightAxis]
/// leaves room for labels on the right too).
Rect plotRect(Size size, {bool rightAxis = false}) =>
    Rect.fromLTRB(46, 6, size.width - (rightAxis ? 46 : 8), size.height - 20);

/// Converts an x position on the canvas to a store time.
double timeAtX(double x, Size size, double end, double window, {bool rightAxis = false}) {
  final r = plotRect(size, rightAxis: rightAxis);
  return end - window + ((x - r.left) / r.width).clamp(0.0, 1.0) * window;
}

class ChartPainter extends CustomPainter {
  ChartPainter({
    required this.config,
    required this.store,
    required this.end,
    required this.cursor,
    required this.version,
    required this.revision,
    required this.textColor,
    required this.gridColor,
    required this.surfaceColor,
    required this.brightness,
    this.unitSystem = UnitSystem.metric,
  });

  final ChartConfig config;
  final DataStore store;

  /// Time at the right edge.
  final double end;
  final double? cursor;
  final int version;

  /// Dashboard configuration revision (settings changed).
  final int revision;
  final Color textColor;
  final Color gridColor;
  final Color surfaceColor;
  final Brightness brightness;
  final UnitSystem unitSystem;

  @override
  void paint(Canvas canvas, Size size) {
    final rightAxis = config.hasRightAxis;
    final plot = plotRect(size, rightAxis: rightAxis);
    if (plot.width < 20 || plot.height < 20) return;
    final window = config.window;
    final start = end - window;
    final visible = [
      for (final s in config.series)
        if (s.visible) (cfg: s, data: store[s.pid], cv: units.converter(s.def)),
    ];

    // Per-series value ranges over the visible window.
    final ranges = <int, (double, double)>{};
    for (final v in visible) {
      final d = v.data;
      if (d == null || d.isEmpty) continue;
      final from = math.max(0, d.lowerBound(start) - 1);
      var lo = double.infinity, hi = double.negativeInfinity;
      for (var i = from; i < d.length && d.timeAt(i) <= end; i++) {
        final x = v.cv(d.valueAt(i));
        if (x < lo) lo = x;
        if (x > hi) hi = x;
      }
      if (lo.isFinite) ranges[v.cfg.pid] = (lo, hi);
    }

    final normalized = config.scale == ChartScale.normalized;
    final tickTarget = math.max(2, math.min(8, (plot.height / 70).floor()));

    // One axis per side in use; each has its own (auto or fixed) range.
    _Axis axisFor(AxisSide side, double? fixedLo, double? fixedHi) {
      var lo = fixedLo ?? double.infinity;
      var hi = fixedHi ?? double.negativeInfinity;
      for (final s in config.seriesOn(side)) {
        final r = ranges[s.pid];
        if (r == null || !s.visible) continue;
        if (fixedLo == null) lo = math.min(lo, r.$1);
        if (fixedHi == null) hi = math.max(hi, r.$2);
      }
      if (!lo.isFinite || !hi.isFinite) {
        // No data yet: show the fixed end (if any) and something sensible.
        lo = lo.isFinite ? lo : (hi.isFinite ? hi - 1 : 0);
        hi = hi.isFinite ? hi : lo + 1;
      }
      if (hi <= lo) hi = lo + 1;
      final n = niceTicks(lo, hi, target: tickTarget);
      final aLo = fixedLo ?? n.lo, aHi = math.max(fixedHi ?? n.hi, (fixedLo ?? n.lo) + 1e-9);
      return _Axis(aLo, aHi, n.ticks.where((t) => t >= aLo - 1e-9 && t <= aHi + 1e-9).toList(), n.step);
    }

    final _Axis left;
    _Axis? right;
    if (normalized) {
      left = _Axis(0, 100, const [0, 25, 50, 75, 100], 25);
    } else {
      final leftUsed = config.seriesOn(AxisSide.left).isNotEmpty || !rightAxis;
      right = rightAxis ? axisFor(AxisSide.right, config.y2Min, config.y2Max) : null;
      left = leftUsed ? axisFor(AxisSide.left, config.yMin, config.yMax) : right!;
      // All values on the right: no left labels, the right axis drives the grid.
      if (!leftUsed) right = null;
    }
    final leftLabels = normalized || config.seriesOn(AxisSide.left).isNotEmpty || !rightAxis;

    double x(double t) => plot.left + (t - start) / window * plot.width;
    double yOn(_Axis a, double v) => plot.bottom - (v - a.lo) / (a.hi - a.lo) * plot.height;
    double yAxis(double v) => yOn(left, v);
    double Function(double) yFor(SeriesConfig s) {
      if (!normalized) {
        final r = right;
        return s.axis == AxisSide.right && r != null ? (v) => yOn(r, v) : yAxis;
      }
      final r = ranges[s.pid];
      if (r == null) return (_) => plot.center.dy;
      final span = r.$2 - r.$1;
      if (span < 1e-9) return (_) => plot.center.dy;
      // 5 % margin so lines don't touch the frame.
      return (v) => yAxis(5 + (v - r.$1) / span * 90);
    }

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final labelStyle = TextStyle(color: textColor, fontSize: 10.5, fontFeatures: const [FontFeature.tabularFigures()]);

    // An axis that serves one value takes that value's color (labels and
    // axis line); an axis shared by several values stays neutral.
    Color? axisColor(AxisSide side) {
      if (normalized) return null;
      final on = config.seriesOn(side).where((s) => s.visible).toList();
      return on.length == 1 ? on.first.colorFor(brightness) : null;
    }

    void axisLine(double x, Color? color) {
      if (color == null) return;
      canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), Paint()
        ..color = color
        ..strokeWidth = 2);
    }

    // Horizontal grid (from the main axis) and Y labels on each side.
    final mainSide = leftLabels ? AxisSide.left : AxisSide.right;
    final mainColor = axisColor(mainSide);
    final mainStyle = mainColor == null ? labelStyle : labelStyle.copyWith(color: mainColor);
    for (final t in left.ticks) {
      final y = yAxis(t);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final label = normalized ? '${t.round()}%' : formatTick(t, left.step);
      if (leftLabels) {
        _text(canvas, label, mainStyle, Offset(plot.left - 6, y), align: Alignment.centerRight);
      } else {
        _text(canvas, label, mainStyle, Offset(plot.right + 6, y), align: Alignment.centerLeft);
      }
    }
    axisLine(leftLabels ? plot.left : plot.right, mainColor);
    final r = right;
    if (r != null) {
      // Right axis: its own ticks, a short mark at the edge instead of grid lines.
      final rc = axisColor(AxisSide.right);
      final rStyle = rc == null ? labelStyle : labelStyle.copyWith(color: rc);
      final tickPaint = rc == null ? gridPaint : (Paint()..color = rc..strokeWidth = 1);
      for (final t in r.ticks) {
        final y = yOn(r, t);
        canvas.drawLine(Offset(plot.right, y), Offset(plot.right + 3, y), tickPaint);
        _text(canvas, formatTick(t, r.step), rStyle, Offset(plot.right + 6, y), align: Alignment.centerLeft);
      }
      axisLine(plot.right, rc);
    }

    // Time grid and labels, relative to the right edge.
    const steps = [1.0, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800];
    final tStep = steps.firstWhere((s) => window / s <= math.max(2, math.min(10, plot.width / 110)), orElse: () => 1800);
    for (var k = 0.0; k <= window + 1e-9; k += tStep) {
      final xx = plot.right - k / window * plot.width;
      canvas.drawLine(Offset(xx, plot.top), Offset(xx, plot.bottom), gridPaint..color = gridColor.withValues(alpha: 0.5));
      // The leftmost label would collide with the lowest Y label.
      if (xx - plot.left < 24) continue;
      _text(canvas, _timeLabel(k, window), labelStyle, Offset(xx, plot.bottom + 3), align: Alignment.topCenter);
    }
    gridPaint.color = gridColor;

    canvas.save();
    canvas.clipRect(plot.inflate(1));

    // Thresholds (dashed, in the critical color).
    for (final v in visible) {
      final y = yFor(v.cfg);
      for (final wm in [v.cfg.warnAbove, v.cfg.warnBelow]) {
        if (wm == null) continue;
        final w = v.cv(wm);
        if (normalized && ranges[v.cfg.pid] == null) continue;
        _dashed(canvas, y(w), plot, Paint()
          ..color = criticalColor.withValues(alpha: 0.8)
          ..strokeWidth = 1);
      }
    }

    // Series lines, min/max per pixel column.
    for (final v in visible) {
      final d = v.data;
      if (d == null || d.isEmpty) continue;
      final y = yFor(v.cfg);
      final path = Path();
      var first = true;
      var col = -1 << 30;
      var cMin = 0.0, cMax = 0.0, cLast = 0.0, cFirst = 0.0;
      void flush() {
        if (col == -1 << 30) return;
        final px = col.toDouble();
        if (first) {
          path.moveTo(px, y(cFirst));
          first = false;
        } else {
          path.lineTo(px, y(cFirst));
        }
        if (cMin != cMax) {
          path.lineTo(px, y(cMin));
          path.lineTo(px, y(cMax));
        }
        path.lineTo(px, y(cLast));
      }

      final from = math.max(0, d.lowerBound(start) - 1);
      for (var i = from; i < d.length; i++) {
        final t = d.timeAt(i);
        if (t > end) {
          // Include one point past the edge so the line reaches it.
          flush();
          col = x(t).floor();
          cFirst = cMin = cMax = cLast = v.cv(d.valueAt(i));
          break;
        }
        final px = x(t).floor();
        final val = v.cv(d.valueAt(i));
        if (px != col) {
          flush();
          col = px;
          cFirst = cMin = cMax = cLast = val;
        } else {
          cMin = math.min(cMin, val);
          cMax = math.max(cMax, val);
          cLast = val;
        }
      }
      flush();
      canvas.drawPath(
        path,
        Paint()
          ..color = v.cfg.colorFor(brightness)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();

    // Crosshair with markers (>= 8 px, ringed in the surface color).
    final c = cursor;
    if (c != null && c >= start && c <= end) {
      final cx = x(c);
      canvas.drawLine(Offset(cx, plot.top), Offset(cx, plot.bottom), Paint()
        ..color = textColor.withValues(alpha: 0.6)
        ..strokeWidth = 1);
      for (final v in visible) {
        final raw = valueAt(v.data, c);
        if (raw == null) continue;
        final p = Offset(cx, yFor(v.cfg)(v.cv(raw)));
        if (!plot.inflate(4).contains(p)) continue;
        canvas.drawCircle(p, 5, Paint()..color = surfaceColor);
        canvas.drawCircle(p, 4, Paint()..color = v.cfg.colorFor(brightness));
      }
    }
  }

  /// "-30s" for short windows, "-4:30" (minutes:seconds) from 2 minutes up.
  static String _timeLabel(double k, double window) {
    if (k == 0) return '0';
    final secs = k.round();
    if (window < 120) return '-${secs}s';
    final m = secs ~/ 60, s = secs % 60;
    return s == 0 ? '-${m}m' : '-$m:${s.toString().padLeft(2, '0')}';
  }

  static void _dashed(Canvas canvas, double y, Rect plot, Paint paint) {
    if (y < plot.top - 1 || y > plot.bottom + 1) return;
    for (var x = plot.left; x < plot.right; x += 8) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, plot.right), y), paint);
    }
  }

  static void _text(Canvas canvas, String text, TextStyle style, Offset at, {required Alignment align}) {
    final tp = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr)..layout();
    final dx = switch (align) {
      Alignment.centerRight => -tp.width,
      Alignment.topCenter => -tp.width / 2,
      _ => 0.0,
    };
    final dy = align == Alignment.centerRight || align == Alignment.centerLeft ? -tp.height / 2 : 0.0;
    tp.paint(canvas, at + Offset(dx, dy));
  }

  @override
  bool shouldRepaint(ChartPainter old) =>
      old.version != version ||
      old.revision != revision ||
      old.end != end ||
      old.cursor != cursor ||
      !identical(old.config, config) ||
      old.textColor != textColor ||
      old.brightness != brightness ||
      old.unitSystem != unitSystem;
}

class _Axis {
  const _Axis(this.lo, this.hi, this.ticks, this.step);
  final double lo, hi;
  final List<double> ticks;
  final double step;
}
