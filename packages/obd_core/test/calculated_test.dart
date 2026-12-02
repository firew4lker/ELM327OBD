import 'package:obd_core/obd_core.dart';
import 'package:test/test.dart';

void main() {
  group('Expression', () {
    double? ev(String f, [Map<int, double> v = const {}]) => Expression.parse(f).evaluate(v);

    test('precedence, parentheses, unary minus, power', () {
      expect(ev('1 + 2 * 3'), 7);
      expect(ev('(1 + 2) * 3'), 9);
      expect(ev('-2 ^ 2'), 4); // unary binds tighter: (-2)^2
      expect(ev('2 ^ 3 ^ 2'), 512); // right-associative
      expect(ev('10 / 4 - 1.5'), 1);
      expect(ev('1e3 + .5'), 1000.5);
    });

    test('PIDs and functions', () {
      final e = Expression.parse('max({0D}, 1) * abs({06}) + min(1, 2, 3)');
      expect(e.inputs, {0x0D, 0x06});
      expect(e.evaluate({0x0D: 0, 0x06: -2}), 3);
      expect(e.evaluate({0x0D: 50, 0x06: 2}), 101);
      expect(ev('sqrt(16) + round(2.6)'), 7);
    });

    test('missing input or division by zero gives null', () {
      expect(ev('{0C} + 1'), isNull);
      expect(ev('1 / {0D}', {0x0D: 0}), isNull);
    });

    test('errors point at the problem', () {
      for (final bad in ['', '1 +', '(1 + 2', '{0C', '{XYZ}', 'foo(1)', 'max(1)', '1 2', '{123}']) {
        expect(() => Expression.parse(bad), throwsFormatException, reason: bad);
      }
    });

    test('validateFormula', () {
      expect(validateFormula('{0B} - {33}'), isNull);
      expect(validateFormula('1 + 2'), contains('at least one PID'));
      expect(validateFormula('{01} * 2'), contains('not a numeric'));
      expect(validateFormula('{0C} +'), contains('position'));
    });
  });

  group('CalculatedEngine', () {
    late DataStore store;
    late CalculatedEngine engine;
    setUp(() {
      store = DataStore();
      engine = CalculatedEngine(store)..setAll(builtInCalculatedPids());
    });
    tearDown(() => engine.dispose());

    test('registers definitions', () {
      final def = pidDefOf(firstCalculatedPid + 2)!;
      expect(def.name, 'Boost pressure');
      expect(def.isNumeric, isTrue);
      expect(chartablePids.map((p) => p.pid), contains(firstCalculatedPid + 2));
      expect(engine.inputsOf(firstCalculatedPid + 2), {0x0B, 0x33});
      expect(engine.inputsOf(0x0C), {0x0C});
    });

    test('computes when inputs arrive, at the same time', () {
      store.add(0x33, 101, 1.0);
      expect(store[firstCalculatedPid + 2], isNull); // MAP missing
      store.add(0x0B, 151, 1.1);
      final boost = store[firstCalculatedPid + 2]!;
      expect(boost.latestValue, 50);
      expect(boost.latestTime, 1.1);
    });

    test('fuel flow and consumption from MAF and speed', () {
      store.add(0x0D, 100, 2.0); // km/h
      store.add(0x10, 20, 2.0); // g/s
      final flow = store[firstCalculatedPid]!.latestValue!;
      expect(flow, closeTo(20 * 3600 / (14.7 * 745), 1e-9)); // ~6.57 L/h
      expect(store[firstCalculatedPid + 1]!.latestValue, closeTo(flow / 100 * 100, 1e-9));
    });

    test('stale inputs are ignored', () {
      store.add(0x33, 101, 1.0);
      store.add(0x0B, 151, 10.0); // baro is 9 s old
      expect(store[firstCalculatedPid + 2], isNull);
    });

    test('idle during replay', () {
      store.clockOverride = () => 0;
      store.add(0x33, 101, 0);
      store.add(0x0B, 151, 0);
      expect(store[firstCalculatedPid + 2], isNull);
    });

    test('JSON round trip', () {
      final c = CalculatedPid(id: firstUserCalculatedPid, name: 'Mine', unit: 'x', formula: '{0C} / 2', max: 4000);
      final back = CalculatedPid.fromJson(c.toJson());
      expect(back.formula, c.formula);
      expect(back.max, 4000);
      expect(back.expression.evaluate({0x0C: 3000}), 1500);
    });
  });

  test('end to end: poller + engine on the emulator', () async {
    final elm = Elm327(EmulatorTransport(latency: Duration.zero));
    await elm.open();
    final client = ObdClient(elm, await elm.initialize());
    final store = DataStore();
    final engine = CalculatedEngine(store)..setAll(builtInCalculatedPids());
    final p = PidPoller(client, store)..subscribe('t', {0x0B: PollPriority.high, 0x33: PollPriority.high});
    p.start();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await p.stop();
    final boost = store[firstCalculatedPid + 2]!;
    expect(boost.length, greaterThan(5));
    expect(boost.latestValue, closeTo(store[0x0B]!.latestValue! - 101, 1e-9));
    engine.dispose();
  });
}
