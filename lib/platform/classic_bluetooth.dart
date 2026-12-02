import 'dart:async';
import 'dart:io';

import 'package:bluez/bluez.dart';
import 'package:flutter/services.dart';
import 'package:obd_core/obd_core.dart';

import 'android_transports.dart';
import 'ble_uart.dart' show looksLikeObdAdapter;
import 'linux_rfcomm.dart';

/// A Bluetooth Classic device: paired, or found by searching.
class ClassicDevice {
  ClassicDevice({required this.address, required this.name, required this.paired, this.rssi});
  final String address;
  final String name;
  final bool paired;
  final int? rssi;

  bool get likelyObd => looksLikeObdAdapter(name);
}

/// Search, list and connect Bluetooth Classic (SPP) adapters from inside the
/// app: Android (Kotlin channel) and Linux (BlueZ + RFCOMM socket). Pairing
/// first is not needed; if an adapter insists, the system asks for the PIN.
class ClassicBluetooth {
  static bool get isSupported => Platform.isAndroid || Platform.isLinux;

  static const _method = MethodChannel('elm327obd/bt_classic');
  static const _discovery = EventChannel('elm327obd/bt_classic/discovery');

  /// Transport for [address] on this platform.
  static ObdTransport transport({required String address, String? name}) => Platform.isAndroid
      ? BtClassicTransport(address: address, name: name)
      : LinuxRfcommTransport(address: address, name: name);

  /// Already-paired devices.
  static Future<List<ClassicDevice>> paired() async {
    if (Platform.isAndroid) {
      return [
        for (final d in await BtClassicTransport.bonded()) ClassicDevice(address: d.address, name: d.name, paired: true),
      ];
    }
    final client = BlueZClient();
    try {
      await client.connect();
      return [
        for (final d in client.devices)
          if (d.paired) ClassicDevice(address: d.address, name: d.alias.isNotEmpty ? d.alias : d.name, paired: true),
      ];
    } on Exception catch (e) {
      throw TransportException('Cannot reach the Bluetooth service (BlueZ)', e);
    } finally {
      await client.close();
    }
  }

  /// Searches for [duration]; each event is the full list found so far.
  static Stream<List<ClassicDevice>> discover({Duration duration = const Duration(seconds: 12)}) =>
      Platform.isAndroid ? _discoverAndroid(duration) : _discoverLinux(duration);

  static Stream<List<ClassicDevice>> _discoverAndroid(Duration duration) async* {
    final found = <String, ClassicDevice>{};
    final out = StreamController<List<ClassicDevice>>();
    final sub = _discovery.receiveBroadcastStream().listen(
      (e) {
        final m = (e as Map).cast<String, Object?>();
        final address = m['address'] as String;
        found[address] = ClassicDevice(
          address: address,
          name: (m['name'] as String?) ?? '',
          paired: (m['paired'] as bool?) ?? false,
          rssi: m['rssi'] as int?,
        );
        out.add(_sorted(found.values));
      },
      onError: (Object e) {
        out.addError(TransportException(e is PlatformException ? (e.message ?? 'Bluetooth error') : '$e'));
        out.close();
      },
      onDone: out.close,
    );
    final timer = Timer(duration, () async {
      try {
        await _method.invokeMethod<void>('cancelDiscovery');
      } catch (_) {}
      await out.close();
    });
    try {
      yield* out.stream;
    } finally {
      timer.cancel();
      await sub.cancel();
    }
  }

  static Stream<List<ClassicDevice>> _discoverLinux(Duration duration) async* {
    final client = BlueZClient();
    BlueZAdapter? adapter;
    try {
      await client.connect();
      if (client.adapters.isEmpty) throw TransportException('No Bluetooth adapter found');
      adapter = client.adapters.first;
      if (!adapter.powered) throw TransportException('Bluetooth is turned off');
      // Classic (BR/EDR) devices only; BLE adapters have their own search.
      try {
        await adapter.setDiscoveryFilter(transport: 'bredr');
      } catch (_) {}
      await adapter.startDiscovery();
      final end = DateTime.now().add(duration);
      while (DateTime.now().isBefore(end)) {
        yield _sorted([
          for (final d in client.devices)
            if (d.adapter.address == adapter.address && (d.name.isNotEmpty || d.paired))
              ClassicDevice(
                address: d.address,
                name: d.alias.isNotEmpty ? d.alias : d.name,
                paired: d.paired,
                rssi: d.rssi == 0 ? null : d.rssi,
              ),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    } on TransportException {
      rethrow;
    } on Exception catch (e) {
      throw TransportException('Bluetooth search failed', e);
    } finally {
      try {
        await adapter?.stopDiscovery();
      } catch (_) {}
      await client.close();
    }
  }

  static List<ClassicDevice> _sorted(Iterable<ClassicDevice> d) => d.toList()
    ..sort((a, b) {
      if (a.likelyObd != b.likelyObd) return a.likelyObd ? -1 : 1;
      if (a.paired != b.paired) return a.paired ? -1 : 1;
      return (b.rssi ?? -200).compareTo(a.rssi ?? -200);
    });
}
