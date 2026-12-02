import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:obd_core/obd_core.dart';
import 'package:universal_ble/universal_ble.dart';

import 'ble_uart.dart';

/// One device found while scanning.
class BleFoundDevice {
  BleFoundDevice(this.id, this.name, this.rssi);
  final String id;
  final String? name;
  int? rssi;

  bool get likelyObd => looksLikeObdAdapter(name);
}

/// Bluetooth Low Energy adapters (Vgate iCar Pro BLE, OBDLink CX, Veepeak
/// BLE, most cheap "BLE" clones). Works on Android, Windows, macOS and Linux.
class BleTransport extends BaseTransport {
  BleTransport({required this.deviceId, this.name, this.connectTimeout = const Duration(seconds: 20)});

  final String deviceId;
  final String? name;
  final Duration connectTimeout;

  BleUart? _uart;
  int _chunk = 20;
  StreamSubscription<bool>? _connSub;
  StreamSubscription<Uint8List>? _valueSub;

  static bool get isSupported =>
      Platform.isAndroid || Platform.isWindows || Platform.isMacOS || Platform.isLinux || Platform.isIOS;

  @override
  String get label => 'Bluetooth LE ${name ?? deviceId}';

  /// Throws a [TransportException] when Bluetooth is off, unsupported or not
  /// permitted; asks for permission on Android.
  static Future<void> ensureReady() async {
    if (Platform.isAndroid && !await UniversalBle.hasPermissions()) {
      await UniversalBle.requestPermissions();
      if (!await UniversalBle.hasPermissions()) {
        throw TransportException('Bluetooth permission was not granted');
      }
    }
    final state = await UniversalBle.getBluetoothAvailabilityState();
    switch (state) {
      case AvailabilityState.poweredOn:
        return;
      case AvailabilityState.poweredOff:
        throw TransportException('Bluetooth is turned off');
      case AvailabilityState.unsupported:
        throw TransportException('This device has no Bluetooth LE support');
      case AvailabilityState.unauthorized:
        throw TransportException('The app is not allowed to use Bluetooth');
      default:
        throw TransportException('Bluetooth is not ready ($state)');
    }
  }

  /// Scans for [duration], reporting the growing device list.
  static Stream<List<BleFoundDevice>> scan({Duration duration = const Duration(seconds: 8)}) async* {
    await ensureReady();
    final found = <String, BleFoundDevice>{};
    final updates = StreamController<List<BleFoundDevice>>();
    final sub = UniversalBle.scanStream.listen((d) {
      final existing = found[d.deviceId];
      if (existing == null) {
        found[d.deviceId] = BleFoundDevice(d.deviceId, d.name, d.rssi);
      } else {
        existing.rssi = d.rssi ?? existing.rssi;
      }
      updates.add(_sorted(found.values));
    });
    await UniversalBle.startScan();
    final timer = Timer(duration, () => updates.close());
    try {
      yield* updates.stream;
    } finally {
      timer.cancel();
      await sub.cancel();
      try {
        await UniversalBle.stopScan();
      } catch (_) {}
    }
  }

  static List<BleFoundDevice> _sorted(Iterable<BleFoundDevice> d) => d.toList()
    ..sort((a, b) {
      if (a.likelyObd != b.likelyObd) return a.likelyObd ? -1 : 1;
      final named = (a.name?.isNotEmpty ?? false) == (b.name?.isNotEmpty ?? false);
      if (!named) return (a.name?.isNotEmpty ?? false) ? -1 : 1;
      return (b.rssi ?? -200).compareTo(a.rssi ?? -200);
    });

  @override
  Future<void> open() async {
    if (isOpen) return;
    await ensureReady();
    try {
      await UniversalBle.connect(deviceId, timeout: connectTimeout);
    } catch (e) {
      throw TransportException('Cannot connect to ${name ?? deviceId}', e);
    }

    try {
      final services = await UniversalBle.discoverServices(deviceId);
      final uart = pickUart([
        for (final s in services)
          GattService(s.uuid, [
            for (final c in s.characteristics)
              GattChar(
                c.uuid,
                notify: c.properties.contains(CharacteristicProperty.notify),
                indicate: c.properties.contains(CharacteristicProperty.indicate),
                write: c.properties.contains(CharacteristicProperty.write),
                writeNoResponse: c.properties.contains(CharacteristicProperty.writeWithoutResponse),
              ),
          ]),
      ]);
      if (uart == null) {
        throw TransportException('${name ?? deviceId} has no serial (UART) service; is it an OBD adapter?');
      }
      _uart = uart;

      _valueSub = UniversalBle.characteristicValueStream(deviceId, uart.notifyChar, serviceId: uart.service)
          .listen(emit);
      if (uart.useIndicate) {
        await UniversalBle.subscribeIndications(deviceId, uart.service, uart.notifyChar);
      } else {
        await UniversalBle.subscribeNotifications(deviceId, uart.service, uart.notifyChar);
      }

      // A larger MTU lets long replies arrive in fewer packets. Optional.
      try {
        final mtu = await UniversalBle.requestMtu(deviceId, 185);
        _chunk = math.max(20, mtu - 3);
      } catch (_) {
        _chunk = 20;
      }

      _connSub = UniversalBle.connectionStream(deviceId).listen((connected) {
        if (!connected) {
          _cleanup();
          markClosed();
        }
      });
      markOpen();
    } catch (e) {
      _cleanup();
      try {
        await UniversalBle.disconnect(deviceId);
      } catch (_) {}
      if (e is TransportException) rethrow;
      throw TransportException('Bluetooth LE setup failed', e);
    }
  }

  @override
  Future<void> write(List<int> bytes) async {
    final uart = _uart;
    if (uart == null || !isOpen) throw TransportException('Not connected');
    for (var i = 0; i < bytes.length; i += _chunk) {
      final part = Uint8List.fromList(bytes.sublist(i, math.min(i + _chunk, bytes.length)));
      await UniversalBle.write(deviceId, uart.service, uart.writeChar, part,
          withoutResponse: uart.writeWithoutResponse);
    }
  }

  @override
  Future<void> close() async {
    final uart = _uart;
    _cleanup();
    if (uart != null) {
      try {
        await UniversalBle.unsubscribe(deviceId, uart.service, uart.notifyChar);
      } catch (_) {}
    }
    try {
      await UniversalBle.disconnect(deviceId);
    } catch (_) {}
    markClosed();
  }

  void _cleanup() {
    _connSub?.cancel();
    _connSub = null;
    _valueSub?.cancel();
    _valueSub = null;
    _uart = null;
  }
}
