import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:obd_core/obd_core.dart';
import 'package:usb_serial/usb_serial.dart';

/// A paired Bluetooth Classic device (Android).
class PairedDevice {
  PairedDevice(this.name, this.address);
  final String name;
  final String address;
}

/// Bluetooth Classic (SPP) adapters on Android, through the Kotlin channel in
/// MainActivity. On desktops, Classic adapters are used as serial ports.
class BtClassicTransport extends BaseTransport {
  BtClassicTransport({required this.address, this.name});

  final String address;
  final String? name;

  static const _method = MethodChannel('elm327obd/bt_classic');
  static const _data = EventChannel('elm327obd/bt_classic/data');
  StreamSubscription<dynamic>? _sub;

  static bool get isSupported => Platform.isAndroid;

  @override
  String get label => 'Bluetooth ${name ?? address}';

  static Future<void> _ensurePermission() async {
    final ok = await _method.invokeMethod<bool>('permissions') ?? false;
    if (!ok) throw TransportException('Bluetooth permission was not granted');
  }

  static Future<List<PairedDevice>> bonded() async {
    await _ensurePermission();
    try {
      final list = await _method.invokeListMethod<Map<dynamic, dynamic>>('bonded') ?? const [];
      return [for (final m in list) PairedDevice(m['name'] as String? ?? '', m['address'] as String)];
    } on PlatformException catch (e) {
      throw TransportException(e.message ?? 'Bluetooth error');
    }
  }

  @override
  Future<void> open() async {
    if (isOpen) return;
    await _ensurePermission();
    // Listen before connecting so the first reply can't be missed.
    _sub = _data.receiveBroadcastStream().listen(
      (b) => emit(b as Uint8List),
      onDone: () {
        _sub = null;
        markClosed();
      },
      onError: (Object e) {
        _sub = null;
        markClosed(TransportException('Bluetooth error', e));
      },
    );
    try {
      await _method.invokeMethod<void>('connect', {'address': address});
    } on PlatformException catch (e) {
      await _sub?.cancel();
      _sub = null;
      throw TransportException('Cannot connect to ${name ?? address}', e.message);
    }
    markOpen();
  }

  @override
  Future<void> write(List<int> bytes) async {
    if (!isOpen) throw TransportException('Not connected');
    try {
      await _method.invokeMethod<void>('write', {'data': Uint8List.fromList(bytes)});
    } on PlatformException catch (e) {
      throw TransportException('Bluetooth write failed', e.message);
    }
  }

  @override
  Future<void> close() async {
    try {
      await _method.invokeMethod<void>('disconnect');
    } catch (_) {}
    await _sub?.cancel();
    _sub = null;
    markClosed();
  }
}

/// USB-serial adapters plugged into an Android phone (USB OTG): FTDI, CH340,
/// CP210x, PL2303 and CDC-ACM chips.
class UsbOtgTransport extends BaseTransport {
  UsbOtgTransport({this.deviceId, this.baudRate = 38400, this.name});

  /// Android USB device id; null = the first serial device found.
  final int? deviceId;
  final int baudRate;
  final String? name;

  UsbPort? _port;
  StreamSubscription<Uint8List>? _sub;
  StreamSubscription<UsbEvent>? _events;

  static bool get isSupported => Platform.isAndroid;

  static Future<List<UsbDevice>> devices() => UsbSerial.listDevices();

  @override
  String get label => 'USB ${name ?? 'adapter'} @ $baudRate';

  @override
  Future<void> open() async {
    if (isOpen) return;
    final list = await UsbSerial.listDevices();
    if (list.isEmpty) throw TransportException('No USB adapter found. Is it plugged in (with an OTG cable)?');
    final device = deviceId == null
        ? list.first
        : list.firstWhere((d) => d.deviceId == deviceId,
            orElse: () => throw TransportException('The chosen USB adapter is not plugged in'));
    // create() asks the user for USB permission the first time.
    final port = await device.create();
    if (port == null) throw TransportException('Unsupported USB adapter chip');
    if (!await port.open()) throw TransportException('USB permission denied or port busy');
    await port.setDTR(true);
    await port.setRTS(true);
    await port.setPortParameters(baudRate, UsbPort.DATABITS_8, UsbPort.STOPBITS_1, UsbPort.PARITY_NONE);
    _port = port;
    _sub = port.inputStream?.listen(emit, onDone: _closedRemotely, onError: (Object _) => _closedRemotely());
    _events = UsbSerial.usbEventStream?.listen((e) {
      if (e.event == UsbEvent.ACTION_USB_DETACHED && (e.device?.deviceId == device.deviceId)) _closedRemotely();
    });
    markOpen();
  }

  void _closedRemotely() {
    _cleanup();
    markClosed();
  }

  @override
  Future<void> write(List<int> bytes) async {
    final port = _port;
    if (port == null || !isOpen) throw TransportException('Not connected');
    await port.write(Uint8List.fromList(bytes));
  }

  @override
  Future<void> close() async {
    final port = _port;
    _cleanup();
    try {
      await port?.close();
    } catch (_) {}
    markClosed();
  }

  void _cleanup() {
    _sub?.cancel();
    _sub = null;
    _events?.cancel();
    _events = null;
    _port = null;
  }
}

/// Routes this app's sockets over Wi-Fi on Android (the OBD adapter's network
/// has no internet, so Android would otherwise prefer mobile data).
Future<void> bindToWifiOnAndroid() async {
  if (!Platform.isAndroid) return;
  try {
    await const MethodChannel('elm327obd/net').invokeMethod<bool>('bindToWifi');
  } catch (_) {}
}
