import 'dart:convert';

import 'package:elm327obd/platform/linux_rfcomm.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obd_core/obd_core.dart';

void main() {
  test('Bluetooth address parsing (little-endian on the wire)', () {
    expect(parseBdAddr('88:18:56:68:98:EB'), [0xEB, 0x98, 0x68, 0x56, 0x18, 0x88]);
    expect(isBdAddr('88:18:56:68:98:eb'), isTrue);
    expect(isBdAddr('88:18:56:68:98'), isFalse);
    expect(isBdAddr('zz:18:56:68:98:EB'), isFalse);
    expect(() => parseBdAddr('nope'), throwsFormatException);
  });

  test('sockaddr_rc layout: family, address, channel', () {
    final a = sockaddrRc(parseBdAddr('00:11:22:33:44:55'), 1);
    expect(a.length, 10);
    expect(a[0] | (a[1] << 8), 31); // AF_BLUETOOTH, little-endian host
    expect(a.sublist(2, 8), [0x55, 0x44, 0x33, 0x22, 0x11, 0x00]);
    expect(a[8], 1);
  });

  test('transport plumbing over a socket pair: write, read isolate, close', () async {
    final (mine, theirs) = unixSocketPair();
    final t = LinuxRfcommTransport(address: '00:11:22:33:44:55');
    await t.attachFd(mine);
    final elm = Elm327(t);
    await elm.open();

    // Fake adapter on the other end: answer one command.
    final reply = elm.send('ATI', timeout: const Duration(seconds: 3));
    final cmd = await Future(() => rawRead(theirs, 64));
    expect(latin1.decode(cmd), 'ATI\r');
    rawWrite(theirs, latin1.encode('ELM327 v1.5\r\r>'));
    expect((await reply).lines, ['ELM327 v1.5']);

    // The other end hangs up: the transport notices.
    rawClose(theirs);
    await t.done.timeout(const Duration(seconds: 3));
    expect(t.isOpen, isFalse);
  });
}
