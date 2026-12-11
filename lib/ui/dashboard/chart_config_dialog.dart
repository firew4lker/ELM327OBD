import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

import '../../state/dashboard_model.dart';
import '../common/status_colors.dart';
import '../../state/units.dart';

/// Creates or edits a chart. Returns the new config, or null on cancel.
Future<ChartConfig?> showChartConfigDialog(
  BuildContext context, {
  ChartConfig? initial,
  required Set<int> supported,
}) {
  return showDialog<ChartConfig>(
    context: context,
    builder: (_) => _ChartConfigDialog(
        initial: initial?.copy() ?? ChartConfig(), supported: supported),
  );
}

class _ChartConfigDialog extends StatefulWidget {
  const _ChartConfigDialog({required this.initial, required this.supported});
  final ChartConfig initial;
  final Set<int> supported;

  @override
  State<_ChartConfigDialog> createState() => _ChartConfigDialogState();
}

class _ChartConfigDialogState extends State<_ChartConfigDialog> {
  late final ChartConfig c = widget.initial;
  late final _title = TextEditingController(text: c.title);
  late final _yMin = TextEditingController(text: c.yMin?.toString() ?? '');
  late final _yMax = TextEditingController(text: c.yMax?.toString() ?? '');
  late final _y2Min = TextEditingController(text: c.y2Min?.toString() ?? '');
  late final _y2Max = TextEditingController(text: c.y2Max?.toString() ?? '');

  // Gauge range: stored metric, edited in display units; empty = default.
  late final _gMin = TextEditingController(
      text: c.gaugeMin == null || c.series.isEmpty
          ? ''
          : units.inputValue(c.series.first.def, c.gaugeMin!));
  late final _gMax = TextEditingController(
      text: c.gaugeMax == null || c.series.isEmpty
          ? ''
          : units.inputValue(c.series.first.def, c.gaugeMax!));

  List<Widget> _gaugeFields(BuildContext context, Color outline) {
    final def = c.series.isEmpty ? null : c.series.first.def;
    String hint(double v) => def == null ? '' : units.inputValue(def, v);
    return [
      const SizedBox(height: 16),
      Text('Gauge range${def == null ? '' : ' (${units.unitOf(def)})'}',
          style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
            child: TextField(
                controller: _gMin,
                decoration: InputDecoration(
                    labelText: 'Min',
                    hintText: def == null ? null : hint(def.min)))),
        const SizedBox(width: 12),
        Expanded(
            child: TextField(
                controller: _gMax,
                decoration: InputDecoration(
                    labelText: 'Max',
                    hintText: def == null ? null : hint(def.max)))),
      ]),
      const SizedBox(height: 6),
      Text(
        c.series.length > 1
            ? 'A gauge shows one PID: the first one in the list. Remove the others or use a line chart.'
            : 'Leave empty for the PID\'s usual range. Warn limits show as red zones; a mark shows the peak.',
        style: TextStyle(
          color: c.series.length > 1
              ? StatusColors.of(context).warningText
              : outline,
          fontSize: 12,
        ),
      ),
    ];
  }

  late bool _autoY = c.yMin == null && c.yMax == null;
  late bool _autoY2 = c.y2Min == null && c.y2Max == null;

  static const _windows = <double>[10, 30, 60, 120, 300, 600, 1800];

  @override
  void dispose() {
    _title.dispose();
    _yMin.dispose();
    _yMax.dispose();
    _y2Min.dispose();
    _y2Max.dispose();
    _gMin.dispose();
    _gMax.dispose();
    super.dispose();
  }

  Future<void> _addPid() async {
    final pid = await showDialog<int>(
      context: context,
      builder: (_) => _PidPicker(
          exclude: c.series.map((s) => s.pid).toSet(),
          supported: widget.supported),
    );
    if (pid == null) return;
    setState(() {
      final def = pidDefOf(pid)!;
      // A new unit goes on the right axis if that is free (or has the same
      // unit); a third unit needs the normalized scale.
      Set<String> unitsOn(AxisSide a) => c.seriesOn(a).map((s) => s.def.unit).toSet();
      final left = unitsOn(AxisSide.left), right = unitsOn(AxisSide.right);
      var axis = AxisSide.left;
      if (left.isNotEmpty && !left.contains(def.unit)) {
        axis = right.isEmpty || right.contains(def.unit) ? AxisSide.right : AxisSide.left;
      }
      c.series.add(SeriesConfig(
        pid: pid,
        colorSlot: c.nextColorSlot(),
        axis: axis,
        priority:
            def.group == PidGroup.temperature || def.group == PidGroup.distance
                ? PollPriority.low
                : PollPriority.normal,
      ));
      if (c.scale == ChartScale.shared && c.unitsDiffer) c.scale = ChartScale.normalized;
    });
  }

  void _save() {
    final def = c.series.isEmpty ? null : c.series.first.def;
    double? metric(TextEditingController t) {
      final v = double.tryParse(t.text.replaceAll(',', '.'));
      return v == null || def == null ? null : units.toMetric(def, v);
    }

    c.gaugeMin = metric(_gMin);
    c.gaugeMax = metric(_gMax);
    c.title = _title.text.trim();
    double? num(TextEditingController t) => double.tryParse(t.text.replaceAll(',', '.'));
    if (_autoY || c.scale == ChartScale.normalized) {
      c.yMin = null;
      c.yMax = null;
    } else {
      c.yMin = num(_yMin);
      c.yMax = num(_yMax);
      if (c.yMin != null && c.yMax != null && c.yMin! >= c.yMax!) {
        c.yMax = null;
      }
    }
    if (_autoY2 || !c.hasRightAxis) {
      c.y2Min = null;
      c.y2Max = null;
    } else {
      c.y2Min = num(_y2Min);
      c.y2Max = num(_y2Max);
      if (c.y2Min != null && c.y2Max != null && c.y2Min! >= c.y2Max!) {
        c.y2Max = null;
      }
    }
    Navigator.pop(context, c);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outline = theme.colorScheme.outline;
    return AlertDialog(
      title: Text(widget.initial.series.isEmpty && widget.initial.title.isEmpty
          ? 'New chart'
          : 'Edit chart'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _title,
                decoration: InputDecoration(
                    labelText: 'Title', hintText: c.displayTitle),
              ),
              const SizedBox(height: 16),
              SegmentedButton<ChartKind>(
                segments: const [
                  ButtonSegment(
                      value: ChartKind.line,
                      icon: Icon(Icons.show_chart),
                      label: Text('Line chart')),
                  ButtonSegment(
                      value: ChartKind.gauge,
                      icon: Icon(Icons.speed),
                      label: Text('Gauge')),
                ],
                selected: {c.kind},
                onSelectionChanged: (k) => setState(() => c.kind = k.first),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('PIDs', style: theme.textTheme.titleSmall),
                  const SizedBox(width: 8),
                  Text('${c.series.length} of $maxSeries',
                      style: TextStyle(color: outline)),
                  const Spacer(),
                  FilledButton.tonalIcon(
                    onPressed: c.series.length >= maxSeries ? null : _addPid,
                    icon: const Icon(Icons.add),
                    label: const Text('Add PID'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (c.series.isEmpty)
                Text('No PIDs yet.', style: TextStyle(color: outline)),
              for (final s in c.series)
                _SeriesRow(
                  key: ValueKey(s.pid),
                  series: s,
                  supported: widget.supported.isEmpty ||
                      widget.supported.contains(s.pid),
                  showAxis: c.kind == ChartKind.line &&
                      c.scale == ChartScale.shared,
                  onChanged: () => setState(() {}),
                  onRemove: () => setState(() => c.series.remove(s)),
                ),
              if (c.kind == ChartKind.gauge) ..._gaugeFields(context, outline),
              if (c.kind == ChartKind.line) ...[
                const SizedBox(height: 16),
                Text('Scale', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SegmentedButton<ChartScale>(
                  segments: [
                    for (final s in ChartScale.values)
                      ButtonSegment(value: s, label: Text(s.label))
                  ],
                  selected: {c.scale},
                  showSelectedIcon: false,
                  onSelectionChanged: (v) => setState(() => c.scale = v.first),
                ),
                const SizedBox(height: 6),
                Text(
                  c.scale == ChartScale.normalized
                      ? 'Each PID uses the full height for its own range in view. The legend and cursor show real values.'
                      : c.unitsDiffer
                          ? 'Values with different units share an axis, which flattens some of them. Put them on separate axes (Left / Right) or use Normalized.'
                          : 'Choose Left or Right for each value; each axis has its own range.',
                  style: TextStyle(
                    color: c.scale == ChartScale.shared && c.unitsDiffer
                        ? StatusColors.of(context).warningText
                        : outline,
                  ),
                ),
                if (c.scale == ChartScale.shared) ...[
                  const SizedBox(height: 8),
                  if (c.series.isEmpty ||
                      c.seriesOn(AxisSide.left).isNotEmpty)
                    _rangeRow(AxisSide.left, _autoY,
                        (v) => setState(() => _autoY = v), _yMin, _yMax),
                  if (c.hasRightAxis)
                    _rangeRow(AxisSide.right, _autoY2,
                        (v) => setState(() => _autoY2 = v), _y2Min, _y2Max),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text('Time window', style: theme.textTheme.titleSmall),
                    const SizedBox(width: 16),
                    DropdownButton<double>(
                      value: _windows.contains(c.window) ? c.window : 60,
                      items: [
                        for (final w in _windows)
                          DropdownMenuItem(
                              value: w,
                              child: Text(w >= 60
                                  ? '${(w / 60).round()} min'
                                  : '${w.round()} s')),
                      ],
                      onChanged: (v) => setState(() => c.window = v!),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text('Mouse wheel on a chart also zooms time.',
                          style: TextStyle(color: outline)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: c.series.isEmpty ? null : _save,
            child: const Text('Save')),
      ],
    );
  }

  /// "Left axis (°C)": automatic, or a fixed min and max.
  Widget _rangeRow(AxisSide side, bool auto, ValueChanged<bool> onAuto,
      TextEditingController min, TextEditingController max) {
    final unitSet = c.seriesOn(side).map((s) => units.unitOf(s.def)).toSet();
    final unit = unitSet.length == 1 && unitSet.first.isNotEmpty
        ? ' (${unitSet.first})'
        : '';
    final name = side == AxisSide.left ? 'Left axis' : 'Right axis';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(width: 150, child: Text('$name$unit')),
          Switch(value: auto, onChanged: onAuto),
          const SizedBox(width: 8),
          Text(auto ? 'Automatic' : 'Fixed'),
          if (!auto) ...[
            const SizedBox(width: 16),
            Expanded(child: _numberField(min, 'Min')),
            const SizedBox(width: 8),
            Expanded(child: _numberField(max, 'Max')),
          ] else
            const Spacer(),
        ],
      ),
    );
  }

  Widget _numberField(TextEditingController controller, String label) =>
      TextField(
        controller: controller,
        keyboardType:
            const TextInputType.numberWithOptions(decimal: true, signed: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[-0-9.,]'))
        ],
        decoration: InputDecoration(labelText: label, isDense: true),
      );
}

class _SeriesRow extends StatefulWidget {
  const _SeriesRow({
    super.key,
    required this.series,
    required this.supported,
    required this.onChanged,
    required this.onRemove,
    this.showAxis = false,
  });

  final SeriesConfig series;
  final bool supported;

  /// Offer the Left / Right axis choice (real-units line charts).
  final bool showAxis;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  State<_SeriesRow> createState() => _SeriesRowState();
}

class _SeriesRowState extends State<_SeriesRow> {
  late final _above =
      TextEditingController(text: _fmt(widget.series.warnAbove));
  late final _below =
      TextEditingController(text: _fmt(widget.series.warnBelow));

  // Thresholds are stored metric and edited in the chosen units.
  String _fmt(double? v) =>
      v == null ? '' : units.inputValue(widget.series.def, v);

  @override
  void dispose() {
    _above.dispose();
    _below.dispose();
    super.dispose();
  }

  double? _parse(String s) {
    final v = double.tryParse(s.replaceAll(',', '.'));
    return v == null ? null : units.toMetric(widget.series.def, v);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.series;
    final def = s.def;
    final outline = Theme.of(context).colorScheme.outline;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
                color: s.colorFor(Theme.of(context).brightness),
                shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(def.name, overflow: TextOverflow.ellipsis),
                Text(
                  '01${def.hex}${units.unitOf(def).isEmpty ? '' : ' · ${units.unitOf(def)}'}${widget.supported ? '' : ' · not supported'}',
                  style: TextStyle(
                    color: widget.supported
                        ? outline
                        : StatusColors.of(context).warningText,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (widget.showAxis) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: 'Y axis for this value',
              child: DropdownButton<AxisSide>(
                value: s.axis,
                isDense: true,
                items: const [
                  DropdownMenuItem(value: AxisSide.left, child: Text('Left')),
                  DropdownMenuItem(value: AxisSide.right, child: Text('Right')),
                ],
                onChanged: (a) {
                  s.axis = a!;
                  widget.onChanged();
                },
              ),
            ),
          ],
          const SizedBox(width: 8),
          DropdownButton<PollPriority>(
            value: s.priority,
            isDense: true,
            items: [
              for (final p in PollPriority.values)
                DropdownMenuItem(value: p, child: Text(p.label))
            ],
            onChanged: (p) {
              s.priority = p!;
              widget.onChanged();
            },
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 78,
            child: TextField(
              controller: _below,
              decoration:
                  const InputDecoration(labelText: 'Warn <', isDense: true),
              onChanged: (v) => s.warnBelow = _parse(v),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 78,
            child: TextField(
              controller: _above,
              decoration:
                  const InputDecoration(labelText: 'Warn >', isDense: true),
              onChanged: (v) => s.warnAbove = _parse(v),
            ),
          ),
          IconButton(
              tooltip: 'Remove',
              onPressed: widget.onRemove,
              icon: const Icon(Icons.close, size: 18)),
        ],
      ),
    );
  }
}

class _PidPicker extends StatefulWidget {
  const _PidPicker({required this.exclude, required this.supported});
  final Set<int> exclude;
  final Set<int> supported;

  @override
  State<_PidPicker> createState() => _PidPickerState();
}

class _PidPickerState extends State<_PidPicker> {
  String _q = '';
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    final list = chartablePids.where((p) {
      if (!p.isNumeric || widget.exclude.contains(p.pid)) return false;
      if (!_all &&
          widget.supported.isNotEmpty &&
          !widget.supported.contains(p.pid)) {
        return false;
      }
      final q = _q.toLowerCase();
      return q.isEmpty ||
          p.name.toLowerCase().contains(q) ||
          p.hex.toLowerCase().contains(q);
    }).toList();
    return AlertDialog(
      title: const Text('Add PID'),
      content: SizedBox(
        width: 460,
        height: 460,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), hintText: 'Search'),
              onChanged: (v) => setState(() => _q = v),
            ),
            if (widget.supported.isNotEmpty)
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Show PIDs this vehicle does not support'),
                value: _all,
                onChanged: (v) => setState(() => _all = v),
              ),
            if (widget.supported.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Not connected: showing all PIDs.',
                    style: TextStyle(color: outline)),
              ),
            Expanded(
              child: ListView(
                children: [
                  for (final p in list)
                    ListTile(
                      dense: true,
                      title: Text(p.name),
                      subtitle: Text(
                          '01${p.hex}${units.unitOf(p).isEmpty ? '' : ' · ${units.unitOf(p)}'}'),
                      onTap: () => Navigator.pop(context, p.pid),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'))
      ],
    );
  }
}
