import 'package:elm327obd/platform/ble_uart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const gap = GattService('1800', [GattChar('2a00')]);
  const battery = GattService('180f', [GattChar('2a19', notify: true)]);

  test('FFF0 clone: notify FFF1, write FFF2', () {
    final u = pickUart([
      gap,
      const GattService('fff0', [
        GattChar('fff1', notify: true),
        GattChar('fff2', write: true, writeNoResponse: true),
      ]),
    ])!;
    expect(u.service, '0000fff0-0000-1000-8000-00805f9b34fb');
    expect(u.notifyChar, '0000fff1-0000-1000-8000-00805f9b34fb');
    expect(u.writeChar, '0000fff2-0000-1000-8000-00805f9b34fb');
    expect(u.writeWithoutResponse, isTrue);
    expect(u.useIndicate, isFalse);
  });

  test('FFE0 single characteristic for both directions', () {
    final u = pickUart([
      const GattService('ffe0', [GattChar('ffe1', notify: true, write: true)]),
    ])!;
    expect(u.notifyChar, u.writeChar);
    expect(u.writeWithoutResponse, isFalse);
  });

  test('known UART service wins over an unknown one', () {
    final u = pickUart([
      const GattService('0000abcd-0000-1000-8000-00805f9b34fb', [
        GattChar('abce', notify: true),
        GattChar('abcf', write: true),
      ]),
      const GattService('6E400001-B5A3-F393-E0A9-E50E24DCCA9E', [
        GattChar('6e400003-b5a3-f393-e0a9-e50e24dcca9e', notify: true),
        GattChar('6e400002-b5a3-f393-e0a9-e50e24dcca9e', writeNoResponse: true),
      ]),
    ])!;
    expect(u.service, '6e400001-b5a3-f393-e0a9-e50e24dcca9e');
  });

  test('unknown vendor service is still found', () {
    final u = pickUart([
      gap,
      battery,
      const GattService('12345678-1234-1234-1234-123456789abc', [
        GattChar('12345678-1234-1234-1234-123456789abd', indicate: true),
        GattChar('12345678-1234-1234-1234-123456789abe', write: true),
      ]),
    ])!;
    expect(u.useIndicate, isTrue);
  });

  test('standard services only: no UART', () {
    expect(pickUart([gap, battery]), isNull);
  });

  test('adapter name hints', () {
    for (final n in ['OBDII', 'Vgate iCar Pro', 'OBDLink CX', 'IOS-Vlink', 'Veepeak BLE+', 'V-LINK']) {
      expect(looksLikeObdAdapter(n), isTrue, reason: n);
    }
    for (final n in ['JBL Flip', 'Mi Silent Mouse', null, '']) {
      expect(looksLikeObdAdapter(n), isFalse, reason: '$n');
    }
  });
}
