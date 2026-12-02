import 'package:elm327obd/state/units.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obd_core/obd_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => units.set(UnitSystem.metric));

  final coolant = mode01ById[0x05]!;
  final speed = mode01ById[0x0D]!;
  final map = mode01ById[0x0B]!;
  final rpm = mode01ById[0x0C]!;

  test('metric shows values as reported', () async {
    await units.set(UnitSystem.metric);
    expect(units.format(coolant, 90), '90 °C');
    expect(units.format(speed, 100), '100 km/h');
  });

  test('imperial converts temperature, speed, pressure; rpm untouched', () async {
    await units.set(UnitSystem.imperial);
    expect(units.format(coolant, 90), '194 °F');
    expect(units.format(coolant, -40), '-40 °F');
    expect(units.format(speed, 100), '62 mph');
    expect(units.format(map, 101.3), '14.7 psi');
    expect(units.format(rpm, 2450), '2450 rpm');
    expect(units.formatBytes(coolant, [130]), '194 °F'); // 130 - 40 = 90 °C
  });

  test('thresholds round-trip through display units', () async {
    await units.set(UnitSystem.imperial);
    final shown = units.inputValue(coolant, 105); // 221 °F
    expect(shown, '221');
    expect(units.toMetric(coolant, double.parse(shown)), closeTo(105, 0.01));
  });
}
