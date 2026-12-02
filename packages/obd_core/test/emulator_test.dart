import 'package:obd_core/obd_core.dart';
import 'package:test/test.dart';

void main() {
  late Elm327Emulator emu;

  /// Sends a command and returns the reply lines without the prompt.
  List<String> ask(String cmd) => emu
      .process(cmd)
      .replaceAll('>', '')
      .split('\r')
      .where((l) => l.isNotEmpty)
      .toList();

  setUp(() {
    emu = Elm327Emulator();
    ask('ATE0');
  });

  test('first OBD request searches, then answers', () {
    expect(ask('010D'), ['SEARCHING...', '41 0D 00']);
    expect(ask('ATDPN'), ['A6']);
  });

  test('headers show both ECUs and the PCI byte', () {
    ask('ATH1');
    final lines = ask('0100');
    expect(lines.where((l) => l.startsWith('7E8 06 41 00')), hasLength(1));
    expect(lines.where((l) => l.startsWith('7E9 06 41 00')), hasLength(1));
  });

  test('spaces off', () {
    ask('ATS0');
    ask('0100');
    expect(ask('011C'), ['411C06']);
  });

  test('VIN is multi-frame (headers off format)', () {
    final lines = ask('0902');
    expect(lines.sublist(lines.length - 4), [
      '014',
      '0: 49 02 01 31 48 47',
      '1: 43 4D 38 32 36 33 33',
      '2: 41 30 30 34 33 35 32',
    ]);
  });

  test('VIN is multi-frame (headers on format)', () {
    ask('ATH1');
    ask('0100');
    expect(ask('0902'), [
      '7E8 10 14 49 02 01 31 48 47',
      '7E8 21 43 4D 38 32 36 33 33',
      '7E8 22 41 30 30 34 33 35 32',
    ]);
  });

  test('stored DTCs and clearing them', () {
    ask('0100');
    expect(ask('03'), ['43 02 03 01 04 20', '43 00']);
    expect(ask('0101').first, startsWith('41 01 82'));
    expect(ask('04'), ['44', '44']);
    expect(ask('03'), ['43 00', '43 00']);
    expect(ask('0101').first, startsWith('41 01 00'));
    expect(ask('0A'), ['4A 01 04 20', '4A 00']); // permanent codes survive
  });

  test('multi-PID request and response-count digit', () {
    ask('0100');
    expect(ask('010D331').single, startsWith('41 0D 00 33 65'));
  });

  test('unsupported and invalid requests', () {
    ask('0100');
    expect(ask('01FF'), ['NO DATA']);
    expect(ask('ATXYZ'), ['?']);
    expect(ask('01ZZ'), ['?']);
  });

  test('ignition off', () {
    emu.ignitionOn = false;
    expect(ask('0100'), ['SEARCHING...', 'UNABLE TO CONNECT']);
  });
}
