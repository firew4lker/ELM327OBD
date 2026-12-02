import 'package:obd_core/obd_core.dart';
import 'package:test/test.dart';

Future<ObdClient> connect(Elm327Emulator emu) async {
  final elm = Elm327(EmulatorTransport(emulator: emu, latency: Duration.zero));
  await elm.open();
  final info = await elm.initialize();
  return ObdClient(elm, info);
}

void main() {
  test('status: MIL, DTC count, readiness, status values', () async {
    final client = await connect(Elm327Emulator());
    final s = await client.readStatus();
    expect(s.milOn, isTrue);
    expect(s.storedDtcCount, 2);
    expect(s.ecus.map((e) => e.ecu), ['7E8', '7E9']);
    expect(s.readinessSinceClear!.incompleteCount, 1);
    expect(s.readinessThisCycle, isNotNull);
    expect(s.formatted(0x31), '3480 km');
    expect(s.formatted(0x1C), 'EOBD (Europe)');
    expect(s.formatted(0x51), 'Gasoline');
    expect(s.voltage, isNotNull);
  });

  test('supported PIDs per ECU', () async {
    final client = await connect(Elm327Emulator());
    final s = await client.supportedPids();
    expect(s['7E8'], containsAll([0x0C, 0x0D, 0x5C]));
    expect(s['7E9'], {0x01});
  });

  test('DTCs, freeze frame, clearing', () async {
    final client = await connect(Elm327Emulator());
    final report = await client.readDtcs();
    expect(report.stored.map((d) => d.code), ['P0301', 'P0420']);
    expect(report.stored.first.ecu, '7E8');
    expect(report.pending.map((d) => d.code), ['P0171']);
    expect(report.permanent.map((d) => d.code), ['P0420']);
    expect(report.errors, isEmpty);

    final frames = await client.readFreezeFrames();
    expect(frames.single.dtc, 'P0301');
    expect(frames.single.values.map((v) => '${v.def.pid}=${v.text}'), contains('12=2450 rpm'));

    expect(await client.clearDtcs(), ['7E8', '7E9']);
    final after = await client.readDtcs();
    expect(after.stored, isEmpty);
    expect(after.pending, isEmpty);
    expect(after.permanent.map((d) => d.code), ['P0420']);
    expect((await client.readStatus()).milOn, isFalse);
    expect(await client.readFreezeFrames(), isEmpty);
  });

  test('vehicle info', () async {
    final client = await connect(Elm327Emulator());
    final info = await client.readVehicleInfo();
    expect(info.vin, '1HGCM82633A004352');
    expect(info.vinInfo!.manufacturer, 'Honda');
    expect(info.calibrationIds['7E8'], ['EMU-CAL-0001']);
    expect(info.cvns['7E8'], ['1234ABCD']);
    expect(info.ecuNames['7E8'], 'ECM -EngineControl');
    expect(info.fuelType, 'Gasoline');
  });

  test('clone without headers still reads codes and VIN', () async {
    final client = await connect(Elm327Emulator(rejectedCommands: {'ATH1'}));
    final report = await client.readDtcs();
    expect(report.stored.map((d) => d.code), ['P0301', 'P0420']);
    expect(report.stored.first.ecu, 'ECU1');
    final info = await client.readVehicleInfo();
    expect(info.vin, '1HGCM82633A004352');
  });

  test('clearing refused with engine running is reported', () async {
    final emu = Elm327Emulator()..refuseClearWhileRunning = true;
    final client = await connect(emu);
    await expectLater(
      client.clearDtcs(),
      throwsA(isA<ObdNegativeResponse>().having((e) => e.code, 'code', 0x22)),
    );
  });
}
