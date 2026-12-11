import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/dashboard_controller.dart';
import '../../state/dashboard_model.dart';
import '../../state/units.dart';
import 'chart_painter.dart';
import 'gauge_painter.dart';

/// One chart tile: header, legend with live/cursor values, and the plot.
/// Double-click toggles full screen; wheel zooms time; drag pans (pauses).
class ChartCard extends StatelessWidget {
  const ChartCard({
    super.key,
    required this.dash,
    required this.slot,
    required this.onEdit,
    this.compactLegend = false,
  });

  final DashboardController dash;
  final int slot;
  final VoidCallback onEdit;
  final bool compactLegend;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([dash, dash.live, dash.cursor, units]),
      builder: (context, _) {
        final config = dash.layout.slots[slot];
        if (config == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final end = dash.viewEnd;
        final showCursor = dash.syncCursor || dash.cursorSlot == slot;
        final cursor = showCursor ? dash.cursor.value : null;
        final at = cursor ?? end;

        final alarms = <String>[];
        for (final s in config.series) {
          if (!s.visible) continue;
          final v = valueAt(dash.live.store[s.pid], end, maxAge: 5);
          if (v != null && s.isAlarm(v)) {
            alarms.add('${s.def.name} ${s.warnAbove != null && v > s.warnAbove! ? 'above' : 'below'} limit');
          }
        }
        final alarm = alarms.isNotEmpty;
        final supported = dash.live.supported;
        final noneSupported =
            supported.isNotEmpty && config.series.isNotEmpty && config.series.every((s) => !supported.contains(s.pid));
        final maximized = dash.maximized == slot;

        final header = Row(
          children: [
            if (!maximized)
              Draggable<int>(
                data: slot,
                feedback: Material(
                  elevation: 6,
                  borderRadius: BorderRadius.circular(8),
                  color: scheme.surfaceContainerHigh,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Text(config.displayTitle, style: theme.textTheme.titleSmall),
                  ),
                ),
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Tooltip(
                    message: 'Drag to move',
                    child: Icon(Icons.drag_indicator, size: 18, color: scheme.outline),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(config.displayTitle,
                  style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis, maxLines: 1),
            ),
            if (alarm)
              Tooltip(
                message: alarms.join('\n'),
                child: const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(Icons.warning_amber_rounded, color: criticalColor, size: 18),
                ),
              ),
            Text(
              _windowLabel(config.window),
              style: theme.textTheme.labelSmall?.copyWith(color: scheme.outline),
            ),
            PopupMenuButton<String>(
              tooltip: 'Chart options',
              padding: EdgeInsets.zero,
              icon: Icon(Icons.more_vert, size: 18, color: scheme.outline),
              onSelected: (v) {
                switch (v) {
                  case 'edit':
                    onEdit();
                  case 'max':
                    dash.toggleMaximized(slot);
                  case 'dup':
                    if (!dash.duplicate(slot)) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('No empty slot. Make the grid bigger or remove a chart.')),
                      );
                    }
                  case 'remove':
                    dash.setChart(slot, null);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Edit chart…')),
                PopupMenuItem(value: 'max', child: Text(maximized ? 'Restore (Esc)' : 'Full screen')),
                const PopupMenuItem(value: 'dup', child: Text('Duplicate')),
                const PopupMenuItem(value: 'remove', child: Text('Remove')),
              ],
            ),
          ],
        );

        final legend = Wrap(
          spacing: 12,
          runSpacing: 2,
          children: [
            for (var i = 0; i < config.series.length; i++)
              _LegendItem(
                series: config.series[i],
                value: valueAt(dash.live.store[config.series[i].pid], at),
                compact: compactLegend && !maximized,
                showName: config.series.length > 1 || maximized,
                unsupported: supported.isNotEmpty && !supported.contains(config.series[i].pid),
                axis: config.hasRightAxis ? config.series[i].axis : null,
                onTap: () => dash.toggleSeries(slot, i),
              ),
          ],
        );

        return Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: alarm ? const BorderSide(color: criticalColor, width: 2) : BorderSide.none,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 2, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                if (config.kind == ChartKind.line)
                  Padding(padding: const EdgeInsets.only(left: 4, right: 8, bottom: 2), child: legend),
                Expanded(
                  child: config.series.isEmpty
                      ? Center(
                          child: TextButton.icon(
                            onPressed: onEdit,
                            icon: const Icon(Icons.add),
                            label: const Text('Add PIDs'),
                          ),
                        )
                      : noneSupported
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  'This vehicle does not report ${config.series.length == 1 ? 'this PID' : 'these PIDs'}.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: scheme.outline),
                                ),
                              ),
                            )
                          : config.kind == ChartKind.gauge
                              ? _Gauge(dash: dash, slot: slot, config: config, end: end)
                              : _Plot(dash: dash, slot: slot, config: config, end: end, cursor: cursor),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static String _windowLabel(double w) =>
      w >= 60 && w % 60 == 0 ? '${(w / 60).round()} min' : '${w.round()} s';
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.series,
    required this.value,
    required this.onTap,
    this.compact = false,
    this.showName = true,
    this.unsupported = false,
    this.axis,
  });

  final SeriesConfig series;

  /// Which axis the value reads against; null when the chart has one axis.
  final AxisSide? axis;
  final double? value;
  final VoidCallback onTap;

  /// Short names in small charts.
  final bool compact;

  /// False for a single-series chart, whose title already names it.
  final bool showName;
  final bool unsupported;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final def = series.def;
    final dim = !series.visible;
    final text = value == null ? '—' : units.format(def, value!);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: dim ? theme.colorScheme.outline : theme.colorScheme.onSurface,
      decoration: dim ? TextDecoration.lineThrough : null,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Tooltip(
      message: '${def.name} (01${def.hex})'
          '${axis == null ? '' : axis == AxisSide.left ? ', left axis' : ', right axis'}'
          '. Click to ${dim ? 'show' : 'hide'}.',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: dim ? Colors.transparent : series.colorFor(theme.brightness),
                  border: Border.all(color: series.colorFor(theme.brightness), width: 2),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              if (axis != null)
                Text('${axis == AxisSide.left ? 'L' : 'R'} ',
                    style: style?.copyWith(color: theme.colorScheme.outline, fontWeight: FontWeight.w700)),
              if (showName)
                Text('${compact ? series.shortName : def.name}  ',
                    style: style?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              Text(unsupported ? 'not supported' : text,
                  style: unsupported
                      ? style?.copyWith(color: theme.colorScheme.outline)
                      : style?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Plot extends StatelessWidget {
  const _Plot({required this.dash, required this.slot, required this.config, required this.end, required this.cursor});

  final DashboardController dash;
  final int slot;
  final ChartConfig config;
  final double end;
  final double? cursor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      void setCursorAt(Offset p) => dash.setCursor(timeAtX(p.dx, size, end, config.window, rightAxis: config.hasRightAxis), slot);
      return Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) dash.zoom(slot, e.scrollDelta.dy > 0 ? 1.25 : 0.8);
        },
        child: MouseRegion(
          onHover: (e) => setCursorAt(e.localPosition),
          onExit: (_) => dash.setCursor(null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: () => dash.toggleMaximized(slot),
            onHorizontalDragUpdate: (d) {
              final w = plotRect(size, rightAxis: config.hasRightAxis).width;
              if (w > 0) dash.pan(-d.delta.dx / w * config.window);
            },
            onLongPressStart: (d) => setCursorAt(d.localPosition),
            onLongPressMoveUpdate: (d) => setCursorAt(d.localPosition),
            onLongPressEnd: (_) => dash.setCursor(null),
            child: CustomPaint(
              size: size,
              painter: ChartPainter(
                config: config,
                store: dash.live.store,
                end: end,
                cursor: cursor,
                version: dash.live.store.version,
                revision: dash.revision,
                textColor: scheme.onSurfaceVariant,
                gridColor: scheme.outlineVariant.withValues(alpha: 0.45),
                surfaceColor: scheme.surfaceContainerLow,
                brightness: Theme.of(context).brightness,
                unitSystem: units.system,
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Gauge view of the first visible PID of a chart.
class _Gauge extends StatelessWidget {
  const _Gauge({required this.dash, required this.slot, required this.config, required this.end});

  final DashboardController dash;
  final int slot;
  final ChartConfig config;
  final double end;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final series = config.series.firstWhere((s) => s.visible, orElse: () => config.series.first);
    final def = series.def;
    final data = dash.live.store[series.pid];
    final metric = valueAt(data, end, maxAge: 5);
    final peakMetric = (data == null || data.isEmpty) ? null : data.statsSince(double.negativeInfinity)?.max;
    double cv(double v) => units.convert(def, v);
    // Range in display units; conversions such as mpg can reverse it.
    var lo = cv(config.gaugeMin ?? def.min);
    var hi = cv(config.gaugeMax ?? def.max);
    if (lo > hi) (lo, hi) = (hi, lo);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: () => dash.toggleMaximized(slot),
      child: Tooltip(
        message: def.name,
        child: CustomPaint(
          size: Size.infinite,
          painter: GaugePainter(
            value: metric == null ? null : cv(metric),
            min: lo,
            max: hi,
            unit: units.unitOf(def),
            decimals: units.decimals(def),
            color: series.colorFor(Theme.of(context).brightness),
            trackColor: scheme.outlineVariant.withValues(alpha: 0.5),
            textColor: scheme.onSurface,
            mutedColor: scheme.onSurfaceVariant,
            criticalColor: criticalColor,
            peak: peakMetric == null ? null : cv(peakMetric),
            warnAbove: series.warnAbove == null ? null : cv(series.warnAbove!),
            warnBelow: series.warnBelow == null ? null : cv(series.warnBelow!),
          ),
        ),
      ),
    );
  }
}
