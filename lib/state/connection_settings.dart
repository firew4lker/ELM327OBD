import 'package:obd_core/obd_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum TransportKind {
  demo('Demo (simulated car)'),
  wifi('Wi-Fi / TCP'),
  ble('Bluetooth LE'),
  btClassic('Bluetooth (classic, paired)'),
  usb('USB cable (OTG)'),
  serial('USB / Serial / Bluetooth (paired port)');

  const TransportKind(this.label);
  final String label;
}

/// Connection choices, remembered between runs.
class ConnectionSettings {
  ConnectionSettings({
    this.kind = TransportKind.demo,
    this.host = '192.168.0.10',
    this.port = 35000,
    this.serialPort,
    this.baudRate = 38400,
    this.protocol = ObdProtocol.auto,
    this.bleDeviceId,
    this.bleDeviceName,
    this.autoReconnect = true,
    this.btAddress,
    this.btName,
  });

  TransportKind kind;
  String host;
  int port;
  String? serialPort;
  int baudRate;
  ObdProtocol protocol;
  String? bleDeviceId;
  String? bleDeviceName;

  /// Reconnect automatically when an established link drops.
  bool autoReconnect;

  /// Paired Bluetooth Classic adapter (Android).
  String? btAddress;
  String? btName;

  static const _prefix = 'connection.';

  static Future<ConnectionSettings> load() async {
    final p = await SharedPreferences.getInstance();
    return ConnectionSettings(
      kind: TransportKind.values.asNameMap()[p.getString('${_prefix}kind')] ??
          TransportKind.demo,
      host: p.getString('${_prefix}host') ?? '192.168.0.10',
      port: p.getInt('${_prefix}port') ?? 35000,
      serialPort: p.getString('${_prefix}serialPort'),
      baudRate: p.getInt('${_prefix}baudRate') ?? 38400,
      protocol: ObdProtocol.fromNumber(p.getInt('${_prefix}protocol') ?? 0) ??
          ObdProtocol.auto,
      bleDeviceId: p.getString('${_prefix}bleDeviceId'),
      bleDeviceName: p.getString('${_prefix}bleDeviceName'),
      autoReconnect: p.getBool('${_prefix}autoReconnect') ?? true,
      btAddress: p.getString('${_prefix}btAddress'),
      btName: p.getString('${_prefix}btName'),
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('${_prefix}kind', kind.name);
    await p.setString('${_prefix}host', host);
    await p.setInt('${_prefix}port', port);
    if (serialPort != null) await p.setString('${_prefix}serialPort', serialPort!);
    await p.setInt('${_prefix}baudRate', baudRate);
    await p.setInt('${_prefix}protocol', protocol.number);
    if (bleDeviceId != null) await p.setString('${_prefix}bleDeviceId', bleDeviceId!);
    if (bleDeviceName != null) await p.setString('${_prefix}bleDeviceName', bleDeviceName!);
    await p.setBool('${_prefix}autoReconnect', autoReconnect);
    if (btAddress != null) await p.setString('${_prefix}btAddress', btAddress!);
    if (btName != null) await p.setString('${_prefix}btName', btName!);
  }
}
