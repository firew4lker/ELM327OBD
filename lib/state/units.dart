import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum UnitSystem {
  metric('Metric (°C, km/h, km, kPa, L/h)'),
  imperial('Imperial / US (°F, mph, mi, psi, gal/h)');

  const UnitSystem(this.label);
  final String label;
}

class _Conv {
  const _Conv(this.unit, this.to, this.from, this.extraDecimals);
  final String unit;
  final double Function(double) to;
  final double Function(double) from;
  final int extraDecimals;
}

/// Display units. Data stays metric everywhere (that is what OBD reports);
/// values are converted only when shown, and user input converted back.
class Units extends ChangeNotifier {
  Units._() {
    _load();
  }

  static final Units instance = Units._();
  static const _key = 'ui.units';

  UnitSystem system = UnitSystem.metric;
  bool get imperial => system == UnitSystem.imperial;

  static final _imperial = <String, _Conv>{
    '°C': _Conv('°F', (v) => v * 9 / 5 + 32, (v) => (v - 32) * 5 / 9, 0),
    'km/h': _Conv('mph', (v) => v * 0.621371, (v) => v / 0.621371, 0),
    'km': _Conv('mi', (v) => v * 0.621371, (v) => v / 0.621371, 0),
    'kPa': _Conv('psi', (v) => v * 0.1450377, (v) => v / 0.1450377, 1),
    'L/h': _Conv('gal/h', (v) => v * 0.264172, (v) => v / 0.264172, 1),
    // mpg is the inverse of L/100km (US gallons); the same formula both ways.
    'L/100km': _Conv('mpg', _mpg, _mpg, 0),
  };

  static double _mpg(double v) => v <= 0 ? 0 : 235.215 / v;

  _Conv? _conv(String metricUnit) => imperial ? _imperial[metricUnit] : null;

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final s = UnitSystem.values.asNameMap()[p.getString(_key)];
    if (s != null && s != system) {
      system = s;
      notifyListeners();
    }
  }

  Future<void> set(UnitSystem s) async {
    if (s == system) return;
    system = s;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, s.name);
  }

  /// Unit shown for [def].
  String unitOf(PidDef def) => _conv(def.unit)?.unit ?? def.unit;

  /// Metric value -> display value.
  double convert(PidDef def, double metric) => _conv(def.unit)?.to(metric) ?? metric;

  /// Display value (user input) -> metric value.
  double toMetric(PidDef def, double shown) => _conv(def.unit)?.from(shown) ?? shown;

  /// Converter for a PID; identity in metric.
  double Function(double) converter(PidDef def) => _conv(def.unit)?.to ?? _identity;
  static double _identity(double v) => v;

  int decimals(PidDef def) => def.decimals + (_conv(def.unit)?.extraDecimals ?? 0);

  /// Number only, in display units.
  String number(PidDef def, double metric) => convert(def, metric).toStringAsFixed(decimals(def));

  /// "62 °F", "45 mph" ...
  String format(PidDef def, double metric) {
    final u = unitOf(def);
    final n = number(def, metric);
    return u.isEmpty ? n : '$n $u';
  }

  /// Formats raw PID bytes (enumerated PIDs keep their text).
  String formatBytes(PidDef def, List<int> bytes) {
    if (!def.isNumeric || bytes.length < def.bytes) return def.format(bytes);
    return format(def, def.decode!(bytes));
  }

  /// Rounds a threshold for display in an input field.
  String inputValue(PidDef def, double metric) {
    final v = convert(def, metric);
    final d = math.max(decimals(def), 0);
    final s = v.toStringAsFixed(d);
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }
}

/// The app-wide unit preference.
final units = Units.instance;
