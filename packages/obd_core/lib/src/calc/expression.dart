import 'dart:math' as math;

/// Formulas for calculated values, e.g. `{10} * 3600 / (14.7 * 745)`.
///
/// - `{0C}`: the current value of Mode 01 PID 0x0C (metric units)
/// - numbers: `14.7`, `1e3`
/// - operators: `+ - * / ^`, parentheses, unary minus
/// - functions: `min(a, b)`, `max(a, b)`, `abs(x)`, `sqrt(x)`, `round(x)`
///
/// Parsed into a tree once and evaluated many times. Nothing is ever executed
/// as code.
class Expression {
  Expression._(this.source, this._root, this.inputs);

  final String source;
  final _Node _root;

  /// PIDs the formula reads.
  final Set<int> inputs;

  /// Throws [FormatException] with the position of the problem.
  static Expression parse(String source) {
    final p = _Parser(source);
    final root = p.parse();
    return Expression._(source, root, p.inputs);
  }

  /// Null if a needed input is missing or the result isn't a finite number
  /// (e.g. division by zero).
  double? evaluate(Map<int, double> values) {
    try {
      final v = _root.eval(values);
      return v.isFinite ? v : null;
    } on _Missing {
      return null;
    }
  }

  @override
  String toString() => source;
}

class _Missing implements Exception {}

abstract class _Node {
  double eval(Map<int, double> v);
}

class _Num extends _Node {
  _Num(this.value);
  final double value;
  @override
  double eval(Map<int, double> v) => value;
}

class _Pid extends _Node {
  _Pid(this.pid);
  final int pid;
  @override
  double eval(Map<int, double> v) => v[pid] ?? (throw _Missing());
}

class _Neg extends _Node {
  _Neg(this.a);
  final _Node a;
  @override
  double eval(Map<int, double> v) => -a.eval(v);
}

class _Bin extends _Node {
  _Bin(this.op, this.a, this.b);
  final String op;
  final _Node a, b;
  @override
  double eval(Map<int, double> v) {
    final x = a.eval(v), y = b.eval(v);
    return switch (op) {
      '+' => x + y,
      '-' => x - y,
      '*' => x * y,
      '/' => x / y,
      _ => math.pow(x, y).toDouble(),
    };
  }
}

class _Call extends _Node {
  _Call(this.name, this.args);
  final String name;
  final List<_Node> args;
  @override
  double eval(Map<int, double> v) {
    final a = [for (final n in args) n.eval(v)];
    return switch (name) {
      'min' => a.reduce(math.min),
      'max' => a.reduce(math.max),
      'abs' => a[0].abs(),
      'sqrt' => math.sqrt(a[0]),
      'round' => a[0].roundToDouble(),
      _ => double.nan,
    };
  }
}

const _functions = {'min': (2, 8), 'max': (2, 8), 'abs': (1, 1), 'sqrt': (1, 1), 'round': (1, 1)};

/// expr   := term (('+'|'-') term)*
/// term   := power (('*'|'/') power)*
/// power  := unary ('^' power)?          right-associative
/// unary  := '-' unary | primary
/// primary:= number | '{' hex '}' | name '(' args ')' | '(' expr ')'
class _Parser {
  _Parser(this.s);
  final String s;
  int i = 0;
  final Set<int> inputs = {};

  Never _fail(String msg) => throw FormatException(msg, s, i);

  void _ws() {
    while (i < s.length && ' \t\n\r'.contains(s[i])) {
      i++;
    }
  }

  bool _eat(String c) {
    _ws();
    if (i < s.length && s[i] == c) {
      i++;
      return true;
    }
    return false;
  }

  _Node parse() {
    if (s.trim().isEmpty) _fail('The formula is empty');
    final n = _expr();
    _ws();
    if (i < s.length) _fail('Unexpected "${s[i]}"');
    return n;
  }

  _Node _expr() {
    var n = _term();
    while (true) {
      if (_eat('+')) {
        n = _Bin('+', n, _term());
      } else if (_eat('-')) {
        n = _Bin('-', n, _term());
      } else {
        return n;
      }
    }
  }

  _Node _term() {
    var n = _power();
    while (true) {
      if (_eat('*')) {
        n = _Bin('*', n, _power());
      } else if (_eat('/')) {
        n = _Bin('/', n, _power());
      } else {
        return n;
      }
    }
  }

  _Node _power() {
    final base = _unary();
    if (_eat('^')) return _Bin('^', base, _power());
    return base;
  }

  _Node _unary() {
    if (_eat('-')) return _Neg(_unary());
    if (_eat('+')) return _unary();
    return _primary();
  }

  _Node _primary() {
    _ws();
    if (i >= s.length) _fail('The formula ends too early');
    final c = s[i];
    if (_eat('(')) {
      final n = _expr();
      if (!_eat(')')) _fail('Missing ")"');
      return n;
    }
    if (_eat('{')) {
      final start = i;
      while (i < s.length && RegExp(r'[0-9A-Fa-f]').hasMatch(s[i])) {
        i++;
      }
      final hex = s.substring(start, i);
      if (hex.isEmpty || hex.length > 2) _fail('Write a PID as {0C}: two hex digits');
      if (!_eat('}')) _fail('Missing "}"');
      final pid = int.parse(hex, radix: 16);
      inputs.add(pid);
      return _Pid(pid);
    }
    if (RegExp(r'[0-9.]').hasMatch(c)) {
      final m = RegExp(r'(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?').matchAsPrefix(s, i);
      if (m == null) _fail('Bad number');
      i = m.end;
      return _Num(double.parse(m.group(0)!));
    }
    if (RegExp(r'[A-Za-z]').hasMatch(c)) {
      final m = RegExp(r'[A-Za-z]+').matchAsPrefix(s, i)!;
      final name = m.group(0)!.toLowerCase();
      final arity = _functions[name];
      if (arity == null) _fail('Unknown function "$name" (use min, max, abs, sqrt, round)');
      i = m.end;
      if (!_eat('(')) _fail('Missing "(" after $name');
      final args = <_Node>[_expr()];
      while (_eat(',')) {
        args.add(_expr());
      }
      if (!_eat(')')) _fail('Missing ")"');
      if (args.length < arity.$1 || args.length > arity.$2) {
        _fail('$name takes ${arity.$1 == arity.$2 ? arity.$1 : '${arity.$1}-${arity.$2}'} argument(s)');
      }
      return _Call(name, args);
    }
    _fail('Unexpected "$c"');
  }
}
