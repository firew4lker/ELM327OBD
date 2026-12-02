import 'dart:async';
import 'dart:convert';

import 'package:obd_core/obd_core.dart';
import 'package:test/test.dart';

/// Transport that answers each command from a script, to reproduce quirks of
/// real adapters byte for byte.
class ScriptedTransport extends BaseTransport {
  ScriptedTransport(this.replies, {this.chunked = false});

  /// Command -> raw reply (including `>`). Missing entries: no reply at all.
  final Map<String, String> replies;

  /// Deliver replies one byte at a time, like a slow serial port.
  final bool chunked;

  final List<String> sent = [];

  @override
  String get label => 'scripted';

  @override
  Future<void> open() async => markOpen();

  @override
  Future<void> write(List<int> bytes) async {
    final cmd = latin1.decode(bytes).trim();
    sent.add(cmd);
    final reply = replies[cmd];
    if (reply == null) return;
    scheduleMicrotask(() {
      if (chunked) {
        for (final b in latin1.encode(reply)) {
          emit([b]);
        }
      } else {
        emit(latin1.encode(reply));
      }
    });
  }

  @override
  Future<void> close() async => markClosed();
}

void main() {
  group('Elm327 framing and parsing', () {
    test('strips echo, SEARCHING... and blank lines', () async {
      final t = ScriptedTransport({
        '0100': '0100\rSEARCHING...\r41 00 BE 3E B8 11\r\r>',
      });
      final elm = Elm327(t);
      await elm.open();
      final r = await elm.send('0100');
      expect(r.ok, isTrue);
      expect(r.lines, ['41 00 BE 3E B8 11']);
    });

    test('handles replies split into single bytes and NUL junk', () async {
      final t = ScriptedTransport({'ATI': '\x00ELM327 v1.5\r\r>'}, chunked: true);
      final elm = Elm327(t);
      await elm.open();
      final r = await elm.send('ATI');
      expect(r.lines, ['ELM327 v1.5']);
    });

    test('reports NO DATA as an error without throwing', () async {
      final t = ScriptedTransport({'0105': 'NO DATA\r\r>'});
      final elm = Elm327(t);
      await elm.open();
      final r = await elm.send('0105');
      expect(r.error, ElmError.noData);
      expect(() => r.throwIfError(), throwsA(isA<ElmException>()));
    });

    test('times out when no prompt arrives, then keeps working', () async {
      final t = ScriptedTransport({'ATRV': '12.6V\r\r>'});
      final elm = Elm327(t);
      await elm.open();
      await expectLater(
        elm.send('ATXX', timeout: const Duration(milliseconds: 50)),
        throwsA(isA<ElmTimeoutException>()),
      );
      expect(await elm.readVoltage(), 12.6);
    });

    test('runs commands strictly one at a time, in order', () async {
      final t = ScriptedTransport({
        'A': 'one\r>',
        'B': 'two\r>',
        'C': 'three\r>',
      });
      final elm = Elm327(t);
      await elm.open();
      final results = await Future.wait([elm.send('A'), elm.send('B'), elm.send('C')]);
      expect(results.map((r) => r.lines.single), ['one', 'two', 'three']);
      expect(t.sent, ['A', 'B', 'C']);
    });

    test('fails pending and new commands when the link drops', () async {
      final t = ScriptedTransport({});
      final elm = Elm327(t);
      await elm.open();
      final pending = elm.send('0100', timeout: const Duration(seconds: 5));
      await Future<void>.delayed(Duration.zero);
      await t.close();
      await expectLater(pending, throwsA(isA<ElmException>()));
      await expectLater(elm.send('ATI'), throwsA(isA<ElmException>()));
    });
  });

  group('ElmError.classify', () {
    test('recognises common replies', () {
      expect(ElmError.classify('?'), ElmError.unknownCommand);
      expect(ElmError.classify('UNABLE TO CONNECT'), ElmError.unableToConnect);
      expect(ElmError.classify('BUS INIT: ...ERROR'), ElmError.busInitError);
      expect(ElmError.classify('CAN ERROR'), ElmError.canError);
      expect(ElmError.classify('41 0C 1A F8'), isNull);
      expect(ElmError.classify('OK'), isNull);
    });
  });

  group('ObdProtocol', () {
    test('parses ATDPN replies', () {
      expect(ObdProtocol.parseDpn('A6'), (ObdProtocol.can11_500, true));
      expect(ObdProtocol.parseDpn('3'), (ObdProtocol.iso9141, false));
      expect(ObdProtocol.parseDpn('AA'), (ObdProtocol.j1939, true));
    });
  });

  group('initialize() against the emulator', () {
    Future<(Elm327, AdapterInfo)> connect(Elm327Emulator emu) async {
      final elm = Elm327(EmulatorTransport(emulator: emu, latency: Duration.zero));
      await elm.open();
      return (elm, await elm.initialize());
    }

    test('detects adapter, protocol, voltage and vehicle', () async {
      final emu = Elm327Emulator();
      final (_, info) = await connect(emu);
      expect(info.version, '1.5');
      expect(info.protocol, ObdProtocol.can11_500);
      expect(info.protocolAuto, isTrue);
      expect(info.voltage, inInclusiveRange(13.9, 14.3));
      expect(info.vehicleResponded, isTrue);
      expect(info.unsupportedCommands, isEmpty);
      expect(emu.echo, isFalse);
      expect(emu.spaces, isFalse);
      expect(emu.headers, isTrue);
    });

    test('records commands a clone rejects and falls back', () async {
      final emu = Elm327Emulator(identity: 'ELM327 v2.1', rejectedCommands: {'ATAT2', 'AT@1'});
      final (_, info) = await connect(emu);
      expect(info.unsupportedCommands, containsAll(['ATAT2', 'AT@1']));
      expect(info.likelyClone, isTrue);
      expect(info.vehicleResponded, isTrue);
    });

    test('adapter works with the ignition off', () async {
      final (elm, info) = await connect(Elm327Emulator(ignitionOn: false));
      expect(info.vehicleResponded, isFalse);
      expect(info.vehicleError, contains('ignition'));
      expect((await elm.send('ATI')).lines, ['ELM327 v1.5']);
    });
  });
}
