import '../live/data_store.dart';
import '../obd/pids.dart';
import 'expression.dart';

/// A value computed from other PIDs, e.g. fuel consumption from MAF and speed.
class CalculatedPid {
  CalculatedPid({
    required this.id,
    required this.name,
    required this.unit,
    required this.formula,
    this.decimals = 1,
    this.min = 0,
    this.max = 100,
    this.builtIn = false,
  }) : expression = Expression.parse(formula);

  /// PID id, >= [firstCalculatedPid].
  final int id;
  final String name;
  final String unit;
  final String formula;
  final int decimals;
  final double min;
  final double max;

  /// Shipped with the app (can't be deleted, only hidden by not using it).
  final bool builtIn;

  final Expression expression;

  Set<int> get inputs => expression.inputs;

  PidDef get def => PidDef(id, name, unit, 0, PidGroup.calculated,
      min: min, max: max, decimals: decimals, calculated: true);

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'unit': unit,
        'formula': formula,
        'decimals': decimals,
        'min': min,
        'max': max,
      };

  static CalculatedPid fromJson(Map<String, Object?> j) => CalculatedPid(
        id: j['id'] as int,
        name: j['name'] as String,
        unit: (j['unit'] as String?) ?? '',
        formula: j['formula'] as String,
        decimals: (j['decimals'] as int?) ?? 1,
        min: (j['min'] as num?)?.toDouble() ?? 0,
        max: (j['max'] as num?)?.toDouble() ?? 100,
      );
}

/// Checks a formula: syntax, and that it only reads Mode 01 numeric PIDs.
/// Returns an error message, or null when fine.
String? validateFormula(String formula) {
  try {
    final e = Expression.parse(formula);
    if (e.inputs.isEmpty) return 'The formula must use at least one PID, e.g. {0C}';
    for (final pid in e.inputs) {
      final def = mode01ById[pid];
      if (def == null || !def.isNumeric) {
        return 'PID {${pid.toRadixString(16).padLeft(2, '0').toUpperCase()}} is not a numeric Mode 01 PID';
      }
    }
    return null;
  } on FormatException catch (e) {
    final at = e.offset == null ? '' : ' (at position ${e.offset! + 1})';
    return '${e.message}$at';
  }
}

/// Built-in calculated values. Petrol figures assume stoichiometric 14.7:1
/// and 745 g/L fuel density; diesel engines need their own formula.
List<CalculatedPid> builtInCalculatedPids() => [
      CalculatedPid(
        id: firstCalculatedPid,
        name: 'Fuel flow (from MAF, petrol)',
        unit: 'L/h',
        formula: '{10} * 3600 / (14.7 * 745)',
        decimals: 2,
        max: 40,
        builtIn: true,
      ),
      CalculatedPid(
        id: firstCalculatedPid + 1,
        name: 'Fuel consumption (petrol)',
        unit: 'L/100km',
        // Below 5 km/h the per-distance figure is meaningless; cap it.
        formula: 'min({10} * 3600 / (14.7 * 745) / max({0D}, 1) * 100, 50)',
        decimals: 1,
        max: 30,
        builtIn: true,
      ),
      CalculatedPid(
        id: firstCalculatedPid + 2,
        name: 'Boost pressure',
        unit: 'kPa',
        formula: '{0B} - {33}',
        decimals: 0,
        min: -100,
        max: 150,
        builtIn: true,
      ),
      CalculatedPid(
        id: firstCalculatedPid + 3,
        name: 'Total fuel trim B1',
        unit: '%',
        formula: '{06} + {07}',
        decimals: 1,
        min: -25,
        max: 25,
        builtIn: true,
      ),
      CalculatedPid(
        id: firstCalculatedPid + 4,
        name: 'Commanded air-fuel ratio',
        unit: ':1',
        formula: '{44} * 14.7',
        decimals: 1,
        min: 10,
        max: 20,
        builtIn: true,
      ),
    ];

/// First id free for a user-defined value.
const firstUserCalculatedPid = firstCalculatedPid + 0x100;

/// Recomputes calculated values whenever one of their inputs gets a new
/// sample, and adds the result to the same [DataStore] (same timestamp).
/// Idle while a recording is replayed (the recording already holds them).
class CalculatedEngine {
  CalculatedEngine(this.store, {this.maxInputAge = 3}) {
    store.listeners.add(_onSample);
  }

  final DataStore store;

  /// Inputs older than this (seconds) count as missing.
  final double maxInputAge;

  final Map<int, CalculatedPid> _calcs = {};
  final Map<int, Set<int>> _byInput = {};

  void setAll(Iterable<CalculatedPid> calcs) {
    for (final id in _calcs.keys) {
      unregisterCalculatedPid(id);
    }
    _calcs.clear();
    _byInput.clear();
    for (final c in calcs) {
      _calcs[c.id] = c;
      registerCalculatedPid(c.def);
      for (final pid in c.inputs) {
        _byInput.putIfAbsent(pid, () => {}).add(c.id);
      }
    }
  }

  CalculatedPid? operator [](int id) => _calcs[id];
  Iterable<CalculatedPid> get all => _calcs.values;

  /// Mode 01 PIDs needed to compute [pid] (itself if it isn't calculated).
  Set<int> inputsOf(int pid) => _calcs[pid]?.inputs ?? {pid};

  void _onSample(int pid, double t, double _) {
    if (store.replaying) return;
    final dependents = _byInput[pid];
    if (dependents == null) return;
    for (final id in dependents) {
      final c = _calcs[id]!;
      final values = <int, double>{};
      var ok = true;
      for (final input in c.inputs) {
        final s = store[input];
        final v = s?.latestValue;
        if (v == null || t - s!.latestTime! > maxInputAge) {
          ok = false;
          break;
        }
        values[input] = v;
      }
      if (!ok) continue;
      final r = c.expression.evaluate(values);
      if (r != null) store.add(id, r, t);
    }
  }

  void dispose() {
    store.listeners.remove(_onSample);
    for (final id in _calcs.keys) {
      unregisterCalculatedPid(id);
    }
  }
}
