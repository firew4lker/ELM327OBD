import 'package:obd_core/obd_core.dart';
import 'package:test/test.dart';

String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' ');

void main() {
  group('CAN 11-bit, headers on', () {
    final p = ObdResponseParser(protocol: ObdProtocol.can11_500, headersOn: true);

    test('single frames from two ECUs, spaces off', () {
      final r = p.parse(['7E8064101820765 04', '7E90641010000 0000']);
      expect(r.map((e) => e.ecu), ['7E8', '7E9']);
      expect(hex(r[0].data), '41 01 82 07 65 04');
      expect(r[0].isCan, isTrue);
    });

    test('multi-frame VIN', () {
      final r = p.parse([
        '7E8 10 14 49 02 01 31 48 47',
        '7E8 21 43 4D 38 32 36 33 33',
        '7E8 22 41 30 30 34 33 35 32',
      ]);
      expect(r, hasLength(1));
      expect(r.single.data.length, 0x14);
      expect(String.fromCharCodes(r.single.data.sublist(3)), '1HGCM82633A004352');
    });

    test('interleaved multi-frame replies from two ECUs', () {
      final r = p.parse([
        '7E8 10 0A 43 04 01 33 04 20',
        '7E9 03 43 01 07 00',
        '7E8 21 01 71 03 01 00 00 00',
      ]);
      expect(r.map((e) => e.ecu), ['7E8', '7E9']);
      expect(hex(r[0].data), '43 04 01 33 04 20 01 71 03 01');
    });

    test('negative responses are dropped by parse, kept by parseAll', () {
      final lines = ['7E8 03 7F 04 22'];
      expect(p.parse(lines), isEmpty);
      final all = p.parseAll(lines);
      expect(all.single.isNegative, isTrue);
    });
  });

  test('CAN 29-bit multi-frame', () {
    final p = ObdResponseParser(protocol: ObdProtocol.can29_500, headersOn: true);
    final r = p.parse([
      '18DAF110 10 14 49 02 01 31 48 47',
      '18DAF110 21 43 4D 38 32 36 33 33',
      '18DAF110 22 41 30 30 34 33 35 32',
    ]);
    expect(r.single.ecu, '18DAF110');
    expect(ecuDisplayName(r.single.ecu), 'Engine (18DAF110)');
    expect(String.fromCharCodes(r.single.data.sublist(3)), '1HGCM82633A004352');
  });

  test('CAN, headers off: numbered multi-frame and single lines', () {
    final p = ObdResponseParser(protocol: ObdProtocol.can11_500, headersOn: false);
    final r = p.parse([
      '014',
      '0: 49 02 01 31 48 47',
      '1: 43 4D 38 32 36 33 33',
      '2: 41 30 30 34 33 35 32',
      '43 00',
    ]);
    expect(r, hasLength(2));
    expect(r[0].data.length, 20);
    expect(hex(r[1].data), '43 00');
  });

  group('legacy (J1850 / ISO 9141 / KWP)', () {
    final p = ObdResponseParser(protocol: ObdProtocol.iso9141, headersOn: true);

    test('DTC frames, header and checksum removed', () {
      final r = p.parse(['48 6B 10 43 01 33 04 20 00 00 AB', '48 6B 10 43 01 71 00 00 00 00 CD']);
      expect(r.single.ecu, '10');
      expect(r.single.isCan, isFalse);
      expect(r.single.frames, hasLength(2));
      final dtcs = parseDtcResponses(r, DtcKind.stored);
      expect(dtcs.map((d) => d.code), ['P0133', 'P0420', 'P0171']);
    });

    test('VIN in five frames', () {
      final vin = '1HGCM82633A004352'.codeUnits;
      final bytes = [0, 0, 0, ...vin];
      final lines = [
        for (var i = 0; i < 5; i++) '48 6B 10 49 02 0${i + 1} ${hex(bytes.sublist(i * 4, i * 4 + 4))} 00',
      ];
      final r = p.parse(lines);
      expect(r.single.frames, hasLength(5));
    });
  });

  group('DTC decoding', () {
    test('letters and digits', () {
      expect(decodeDtc(0x01, 0x33), 'P0133');
      expect(decodeDtc(0x41, 0x23), 'C0123');
      expect(decodeDtc(0x9A, 0xBC), 'B1ABC');
      expect(decodeDtc(0xC1, 0x00), 'U0100');
      expect(decodeDtc(0x24, 0x2F), 'P242F');
    });

    test('CAN count byte limits the codes', () {
      final r = EcuResponse(ecu: '7E8', data: [0x43, 0x01, 0x03, 0x01, 0x00, 0x00], isCan: true);
      expect(parseDtcResponses([r], DtcKind.stored).map((d) => d.code), ['P0301']);
    });

    test('descriptions', () {
      expect(DtcDatabase.describe('P0420'), contains('Catalyst'));
      expect(DtcDatabase.describe('P0304'), 'Cylinder 4 Misfire Detected');
      expect(DtcDatabase.describe('P0137'), 'O2 Sensor Circuit Low Voltage (Bank 1 Sensor 2)');
      expect(DtcDatabase.describe('P0141'), 'O2 Sensor Heater Circuit (Bank 1 Sensor 2)');
      expect(DtcDatabase.describe('P0353'), 'Ignition Coil "C" Primary/Secondary Circuit');
      expect(DtcDatabase.isManufacturerSpecific('P1234'), isTrue);
      expect(DtcDatabase.isManufacturerSpecific('P3400'), isFalse);
      expect(DtcDatabase.describe('P1234'), startsWith('Manufacturer-specific'));
      expect(DtcDatabase.system('P0300'), 'Ignition system or misfire');
    });
  });

  group('PIDs', () {
    test('split multi-PID payload', () {
      final m = splitPidPayload([0x41, 0x0C, 0x1A, 0xF8, 0x0D, 0x32, 0x05, 0x7B]);
      expect(m.keys, [0x0C, 0x0D, 0x05]);
      expect(mode01ById[0x0C]!.decode!(m[0x0C]!), 1726);
      expect(mode01ById[0x05]!.format(m[0x05]!), '83 °C');
    });

    test('Mode 02 payload has a frame byte', () {
      final m = splitPidPayload([0x42, 0x0C, 0x00, 0x26, 0x48]);
      expect(mode01ById[0x0C]!.decode!(m[0x0C]!), 2450);
    });

    test('supported bitmap', () {
      final s = decodeSupportedBitmap(0x00, [0xBE, 0x1F, 0xA8, 0x13]);
      expect(s, containsAll([0x01, 0x03, 0x04, 0x05, 0x06, 0x07, 0x0C, 0x0D, 0x20]));
      expect(s.contains(0x02), isFalse);
    });

    test('enumerated PIDs', () {
      expect(mode01ById[0x51]!.format([0x04]), 'Diesel');
      expect(mode01ById[0x03]!.format([0x02, 0x00]), 'Closed loop');
    });
  });

  group('readiness', () {
    test('spark ignition, EVAP incomplete', () {
      final r = ReadinessStatus.decode(0x07, 0x65, 0x04);
      expect(r.compressionIgnition, isFalse);
      MonitorState of(String n) => r.monitors.firstWhere((m) => m.name == n).state;
      expect(of('Misfire'), MonitorState.complete);
      expect(of('Catalyst'), MonitorState.complete);
      expect(of('Evaporative system'), MonitorState.incomplete);
      expect(of('Heated catalyst'), MonitorState.notSupported);
      expect(r.incompleteCount, 1);
    });

    test('compression ignition uses diesel monitor names', () {
      final r = ReadinessStatus.decode(0x0F, 0xEB, 0x40);
      expect(r.compressionIgnition, isTrue);
      expect(r.monitors.map((m) => m.name), contains('Particulate filter'));
      expect(r.monitors.firstWhere((m) => m.name == 'Particulate filter').state, MonitorState.incomplete);
    });
  });

  test('VIN decoding', () {
    final v = VinInfo.decode('1HGCM82633A004352', currentYear: 2026);
    expect(v.manufacturer, 'Honda');
    expect(v.country, 'United States');
    expect(v.modelYears, [2003]);
    expect(v.checkDigitValid, isTrue);
    expect(v.isWellFormed, isTrue);
    expect(VinInfo.decode('1HGCM82634A004352').checkDigitValid, isFalse);
  });
}
