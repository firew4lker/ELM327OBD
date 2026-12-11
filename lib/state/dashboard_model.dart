import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

/// Categorical series colors in fixed order, one set per theme (same hues,
/// stepped for each surface). Both validated for colorblind and normal-vision
/// separation against the card surface. In light mode aqua, yellow and
/// magenta are below 3:1 contrast, so charts always keep a text legend.
/// A chart holds at most [maxSeries] PIDs, one slot each.
const seriesColorsDark = [
  Color(0xFF3987E5), // blue
  Color(0xFFD95926), // orange
  Color(0xFF199E70), // aqua
  Color(0xFFC98500), // yellow
  Color(0xFFD55181), // magenta
  Color(0xFF008300), // green
];
const seriesColorsLight = [
  Color(0xFF2A78D6), // blue
  Color(0xFFEB6834), // orange
  Color(0xFF1BAF7A), // aqua
  Color(0xFFEDA100), // yellow
  Color(0xFFE87BA4), // magenta
  Color(0xFF008300), // green
];

Color seriesColor(int slot, Brightness brightness) {
  final list = brightness == Brightness.dark ? seriesColorsDark : seriesColorsLight;
  return list[slot % list.length];
}
const maxSeries = 6;
const maxSlots = 12;

/// Short legend labels for small charts; others fall back to the full name.
const shortPidNames = {
  0x04: 'Load', 0x05: 'Coolant', 0x06: 'STFT B1', 0x07: 'LTFT B1', 0x08: 'STFT B2', 0x09: 'LTFT B2',
  0x0A: 'Fuel press.', 0x0B: 'MAP', 0x0C: 'RPM', 0x0D: 'Speed', 0x0E: 'Timing', 0x0F: 'Intake',
  0x10: 'MAF', 0x11: 'Throttle', 0x14: 'O2 B1S1', 0x15: 'O2 B1S2', 0x16: 'O2 B1S3', 0x17: 'O2 B1S4',
  0x18: 'O2 B2S1', 0x19: 'O2 B2S2', 0x1F: 'Run time', 0x22: 'Rail press.', 0x23: 'Rail press.',
  0x24: 'Lambda', 0x2C: 'EGR cmd', 0x2D: 'EGR error', 0x2E: 'Purge', 0x2F: 'Fuel', 0x33: 'Baro',
  0x34: 'Lambda', 0x3C: 'Cat B1S1', 0x3D: 'Cat B2S1', 0x42: 'Volts', 0x43: 'Abs. load',
  0x44: 'Cmd lambda', 0x45: 'Rel. throttle', 0x46: 'Ambient', 0x47: 'Throttle B', 0x49: 'Pedal D',
  0x4A: 'Pedal E', 0x4C: 'Throttle cmd', 0x52: 'Ethanol', 0x59: 'Rail abs.', 0x5A: 'Pedal',
  0x5B: 'Hybrid batt.', 0x5C: 'Oil', 0x5D: 'Inj. timing', 0x5E: 'Fuel rate', 0x61: 'Demand torque',
  0x62: 'Torque', 0x63: 'Ref. torque', 0xA6: 'Odometer',
};

/// Threshold color; always shown with an icon and text, never alone.
const criticalColor = Color(0xFFD03B3B);

enum ChartScale {
  /// Real units: a left axis, plus a right axis for values set to it.
  shared('Real units'),

  /// Each PID scaled to its own min..max in view (0-100 %); the legend and
  /// cursor show real values. For mixing units such as rpm and °C.
  normalized('Normalized 0-100 %');

  const ChartScale(this.label);
  final String label;
}

/// Which Y axis a value is drawn against (real-units charts).
enum AxisSide { left, right }

class SeriesConfig {
  SeriesConfig({
    required this.pid,
    required this.colorSlot,
    this.priority = PollPriority.normal,
    this.warnAbove,
    this.warnBelow,
    this.visible = true,
    this.axis = AxisSide.left,
  });

  int pid;

  /// Index into [seriesColors]. Stays with the PID so removing another
  /// series never repaints this one.
  int colorSlot;
  PollPriority priority;
  double? warnAbove;
  double? warnBelow;
  bool visible;
  AxisSide axis;

  PidDef get def =>
      pidDefOf(pid) ?? PidDef(pid, 'Deleted calculated value', '', 0, PidGroup.calculated, calculated: true);

  /// Short label for compact legends.
  String get shortName => shortPidNames[pid] ?? def.name;
  Color colorFor(Brightness brightness) => seriesColor(colorSlot, brightness);

  bool isAlarm(double v) => (warnAbove != null && v > warnAbove!) || (warnBelow != null && v < warnBelow!);

  SeriesConfig copy() => SeriesConfig.fromJson(toJson());

  Map<String, Object?> toJson() => {
        'pid': pid,
        'color': colorSlot,
        'priority': priority.name,
        if (warnAbove != null) 'warnAbove': warnAbove,
        if (warnBelow != null) 'warnBelow': warnBelow,
        if (!visible) 'visible': false,
        if (axis == AxisSide.right) 'axis': 'right',
      };

  static SeriesConfig fromJson(Map<String, Object?> j) => SeriesConfig(
        pid: j['pid'] as int,
        colorSlot: (j['color'] as int?) ?? 0,
        priority: PollPriority.values.asNameMap()[j['priority']] ?? PollPriority.normal,
        warnAbove: (j['warnAbove'] as num?)?.toDouble(),
        warnBelow: (j['warnBelow'] as num?)?.toDouble(),
        visible: (j['visible'] as bool?) ?? true,
        axis: j['axis'] == 'right' ? AxisSide.right : AxisSide.left,
      );
}

enum ChartKind {
  line('Line chart'),

  /// Dial with needle for one PID.
  gauge('Gauge');

  const ChartKind(this.label);
  final String label;
}

class ChartConfig {
  ChartConfig({
    this.kind = ChartKind.line,
    this.gaugeMin,
    this.gaugeMax,
    String? id,
    this.title = '',
    List<SeriesConfig>? series,
    this.scale = ChartScale.shared,
    this.window = 60,
    this.yMin,
    this.yMax,
    this.y2Min,
    this.y2Max,
  })  : id = id ?? _newId(),
        series = series ?? [];

  final String id;
  ChartKind kind;

  /// Gauge range in metric units; null = the PID's default range.
  double? gaugeMin;
  double? gaugeMax;
  String title;
  List<SeriesConfig> series;
  ChartScale scale;

  /// Visible time span in seconds.
  double window;

  /// Fixed range of the left axis, in display units; null = automatic.
  double? yMin;
  double? yMax;

  /// Fixed range of the right axis, in display units; null = automatic.
  double? y2Min;
  double? y2Max;

  /// Series drawn against [side] (real-units scale).
  Iterable<SeriesConfig> seriesOn(AxisSide side) => series.where((s) => s.axis == side);

  bool get hasRightAxis => scale == ChartScale.shared && series.any((s) => s.axis == AxisSide.right);

  /// Different units on one axis: some lines get flattened.
  bool get unitsDiffer => scale == ChartScale.normalized
      ? series.map((s) => s.def.unit).toSet().length > 1
      : AxisSide.values.any((a) => seriesOn(a).map((s) => s.def.unit).toSet().length > 1);

  static int _counter = 0;
  static String _newId() => '${DateTime.now().microsecondsSinceEpoch}-${_counter++}';

  String get displayTitle {
    if (title.trim().isNotEmpty) return title.trim();
    if (series.isEmpty) return 'Empty chart';
    return series.map((s) => s.def.name).join(', ');
  }


  /// Lowest color slot not used by another series in this chart.
  int nextColorSlot() {
    final used = series.map((s) => s.colorSlot).toSet();
    for (var i = 0; i < maxSeries; i++) {
      if (!used.contains(i)) return i;
    }
    return 0;
  }

  ChartConfig copy({bool newId = false}) {
    final c = ChartConfig.fromJson(toJson());
    return newId ? ChartConfig.fromJson({...toJson(), 'id': _newId()}) : c;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        if (kind != ChartKind.line) 'kind': kind.name,
        if (gaugeMin != null) 'gaugeMin': gaugeMin,
        if (gaugeMax != null) 'gaugeMax': gaugeMax,
        'title': title,
        'series': [for (final s in series) s.toJson()],
        'scale': scale.name,
        'window': window,
        if (yMin != null) 'yMin': yMin,
        if (yMax != null) 'yMax': yMax,
        if (y2Min != null) 'y2Min': y2Min,
        if (y2Max != null) 'y2Max': y2Max,
      };

  static ChartConfig fromJson(Map<String, Object?> j) => ChartConfig(
        id: j['id'] as String?,
        kind: ChartKind.values.asNameMap()[j['kind']] ?? ChartKind.line,
        gaugeMin: (j['gaugeMin'] as num?)?.toDouble(),
        gaugeMax: (j['gaugeMax'] as num?)?.toDouble(),
        title: (j['title'] as String?) ?? '',
        series: [
          for (final s in (j['series'] as List? ?? const []))
            if (pidDefOf((s as Map)['pid'] as int)?.isNumeric == true || isCalculatedPid(s['pid'] as int)) SeriesConfig.fromJson(s.cast<String, Object?>()),
        ],
        scale: ChartScale.values.asNameMap()[j['scale']] ?? ChartScale.shared,
        window: (j['window'] as num?)?.toDouble() ?? 60,
        yMin: (j['yMin'] as num?)?.toDouble(),
        yMax: (j['yMax'] as num?)?.toDouble(),
        y2Min: (j['y2Min'] as num?)?.toDouble(),
        y2Max: (j['y2Max'] as num?)?.toDouble(),
      );
}

/// Grid sizes offered to the user, as (columns, rows).
const gridSizes = [(1, 1), (2, 1), (2, 2), (3, 2), (3, 3), (4, 3)];

class DashboardLayout {
  DashboardLayout({String? id, required this.name, this.columns = 4, this.rows = 3, List<ChartConfig?>? slots})
      : id = id ?? ChartConfig._newId(),
        slots = _pad(slots ?? const []);

  final String id;
  String name;
  int columns;
  int rows;

  /// Always [maxSlots] entries; null = empty slot. Only the first
  /// columns*rows are shown, the rest are kept for when the grid grows.
  final List<ChartConfig?> slots;

  int get visibleSlots => columns * rows;

  static List<ChartConfig?> _pad(List<ChartConfig?> s) =>
      [for (var i = 0; i < maxSlots; i++) i < s.length ? s[i] : null];

  /// PIDs used by the visible charts, highest priority per PID.
  Map<int, PollPriority> get pids {
    final out = <int, PollPriority>{};
    for (final c in slots.take(visibleSlots).whereType<ChartConfig>()) {
      for (final s in c.series) {
        final cur = out[s.pid];
        if (cur == null || s.priority.every < cur.every) out[s.pid] = s.priority;
      }
    }
    return out;
  }

  DashboardLayout copy({String? name, bool newIds = false}) => DashboardLayout(
        id: newIds ? null : id,
        name: name ?? this.name,
        columns: columns,
        rows: rows,
        slots: [for (final c in slots) c?.copy(newId: newIds)],
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'columns': columns,
        'rows': rows,
        'slots': [for (final c in slots) c?.toJson()],
      };

  static DashboardLayout fromJson(Map<String, Object?> j) => DashboardLayout(
        id: j['id'] as String?,
        name: (j['name'] as String?) ?? 'Layout',
        columns: (j['columns'] as int?) ?? 4,
        rows: (j['rows'] as int?) ?? 3,
        slots: [
          for (final c in (j['slots'] as List? ?? const []))
            c == null ? null : ChartConfig.fromJson((c as Map).cast<String, Object?>()),
        ],
      );
}

// ---- Presets -----------------------------------------------------------------

ChartConfig _chart(String title, List<(int, PollPriority)> pids,
    {ChartScale scale = ChartScale.shared, double window = 60, double? warnAbove, Set<int> right = const {}}) {
  final c = ChartConfig(title: title, scale: scale, window: window);
  for (final (pid, prio) in pids) {
    c.series.add(SeriesConfig(
        pid: pid,
        colorSlot: c.nextColorSlot(),
        priority: prio,
        axis: right.contains(pid) ? AxisSide.right : AxisSide.left));
  }
  if (warnAbove != null) c.series.first.warnAbove = warnAbove;
  return c;
}

ChartConfig _gauge(String title, int pid, PollPriority prio,
        {double? min, double? max, double? warnAbove, double? warnBelow}) =>
    ChartConfig(title: title, kind: ChartKind.gauge, gaugeMin: min, gaugeMax: max, series: [
      SeriesConfig(pid: pid, colorSlot: 0, priority: prio, warnAbove: warnAbove, warnBelow: warnBelow),
    ]);

const _h = PollPriority.high;
const _n = PollPriority.normal;
const _l = PollPriority.low;

List<DashboardLayout> presetLayouts() => [
      DashboardLayout(name: 'Default', columns: 4, rows: 3, slots: [
        _chart('Engine RPM', [(0x0C, _h)]),
        _chart('Vehicle speed', [(0x0D, _h)]),
        _chart('Temperatures', [(0x05, _l), (0x5C, _l), (0x0F, _l)], window: 300, warnAbove: 105),
        _chart('Fuel trims', [(0x06, _n), (0x07, _l)]),
        _chart('Load and throttle', [(0x04, _h), (0x11, _h)]),
        _chart('Air flow', [(0x10, _n)]),
        _chart('Manifold and barometric pressure', [(0x0B, _n), (0x33, _l)]),
        _chart('Timing advance', [(0x0E, _n)]),
        _chart('Voltage', [(0x42, _l)], window: 300),
        _chart('RPM and speed', [(0x0C, _h), (0x0D, _h)], right: {0x0D}),
        _chart('O2 sensors', [(0x14, _n), (0x15, _n)]),
        null,
      ]),
      DashboardLayout(name: 'Gauges', columns: 3, rows: 2, slots: [
        _gauge('Engine RPM', 0x0C, _h, max: 7000, warnAbove: 6000),
        _gauge('Speed', 0x0D, _h, max: 220),
        _gauge('Coolant', 0x05, _l, min: 40, max: 130, warnAbove: 105),
        _gauge('Boost', firstCalculatedPid + 2, _h, min: -100, max: 150),
        _gauge('Consumption', firstCalculatedPid + 1, _n, max: 30),
        _gauge('Voltage', 0x42, _l, min: 10, max: 16, warnBelow: 12),
      ]),
      DashboardLayout(name: 'Fuel trims', columns: 2, rows: 2, slots: [
        _chart('Bank 1 trims', [(0x06, _h), (0x07, _n)]),
        _chart('Bank 2 trims', [(0x08, _h), (0x09, _n)]),
        _chart('O2 sensors', [(0x14, _h), (0x15, _n)]),
        _chart('Air flow and load', [(0x10, _n), (0x04, _n)], scale: ChartScale.normalized),
      ]),
      DashboardLayout(name: 'Warm-up', columns: 2, rows: 2, slots: [
        _chart('Coolant and oil', [(0x05, _n), (0x5C, _n)], window: 600, warnAbove: 105),
        _chart('Intake and ambient air', [(0x0F, _n), (0x46, _l)], window: 600),
        _chart('Engine RPM', [(0x0C, _h)]),
        _chart('Voltage', [(0x42, _l)], window: 600),
      ]),
    ];
