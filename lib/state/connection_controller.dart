import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:obd_core/obd_core.dart';

import '../platform/android_transports.dart';
import '../platform/ble_transport.dart';
import '../platform/classic_bluetooth.dart';
import '../platform/serial_transport.dart';
import 'connection_settings.dart';

enum LinkStatus { disconnected, connecting, connected, reconnecting, error }

/// Owns the adapter connection and the traffic log. One per app.
class ConnectionController extends ChangeNotifier {
  ConnectionController(this.settings);

  final ConnectionSettings settings;

  LinkStatus status = LinkStatus.disconnected;
  String? message;
  AdapterInfo? info;
  Elm327? _elm;
  StreamSubscription<TrafficEntry>? _trafficSub;

  /// Traffic log for the terminal; it has its own notifier so log updates
  /// don't rebuild the whole UI.
  final TrafficLog log = TrafficLog();

  Elm327? get elm => _elm;
  bool get isConnected => status == LinkStatus.connected;
  bool get isBusy => status == LinkStatus.connecting || status == LinkStatus.reconnecting;

  /// Bumped by connect/disconnect so a running reconnect loop stops.
  int _generation = 0;
  static const _reconnectDelays = [2, 3, 5, 8, 13];

  ObdTransport _createTransport() => switch (settings.kind) {
        TransportKind.demo => EmulatorTransport(),
        TransportKind.wifi => TcpTransport(host: settings.host, port: settings.port),
        TransportKind.ble => BleTransport(
            deviceId: settings.bleDeviceId ??
                (throw TransportException('Scan for and choose a Bluetooth LE adapter first')),
            name: settings.bleDeviceName,
          ),
        TransportKind.btClassic => ClassicBluetooth.transport(
            address: settings.btAddress ??
                (throw TransportException('Choose a Bluetooth adapter first')),
            name: settings.btName,
          ),
        TransportKind.usb => UsbOtgTransport(baudRate: settings.baudRate),
        TransportKind.serial => SerialTransport(
            portName: settings.serialPort ??
                (throw TransportException('Choose a serial port first')),
            baudRate: settings.baudRate,
          ),
      };

  /// Connects with [settings]; [save] remembers them for next time.
  Future<void> connect({bool save = true}) async {
    if (isBusy || isConnected) return;
    if (save) await settings.save();
    _generation++;
    _set(LinkStatus.connecting, 'Connecting…');
    info = null;
    try {
      await _establish(LinkStatus.connecting);
    } catch (e) {
      log.add(TrafficEntry(TrafficKind.error, e.toString()));
      await _teardown();
      _set(LinkStatus.error, _friendly(e));
    }
  }

  /// Opens the transport and initialises the adapter; throws on failure.
  Future<void> _establish(LinkStatus during) async {
    if (settings.kind == TransportKind.wifi) await bindToWifiOnAndroid();
    final elm = Elm327(_createTransport());
    _elm = elm;
    _trafficSub = elm.traffic.listen(log.add);
    await elm.open();
    elm.transport.done.then(
      (_) => _onLinkDropped(elm),
      onError: (Object _) => _onLinkDropped(elm),
    );
    _set(during, during == LinkStatus.reconnecting ? message : 'Initialising adapter…');
    info = await elm.initialize(protocol: settings.protocol);
    _set(
      LinkStatus.connected,
      info!.vehicleResponded
          ? 'Connected'
          : 'Adapter connected, vehicle not responding: ${info!.vehicleError}',
    );
  }

  void setAutoReconnect(bool v) {
    settings.autoReconnect = v;
    settings.save();
    notifyListeners();
  }

  Future<void> disconnect() async {
    _generation++; // stops a reconnect loop
    await _teardown();
    info = null;
    _set(LinkStatus.disconnected, 'Disconnected');
  }

  /// Retries with growing delays after an established link dropped.
  Future<void> _reconnect() async {
    final gen = ++_generation;
    for (var i = 0; i < _reconnectDelays.length; i++) {
      _set(LinkStatus.reconnecting,
          'Connection lost. Reconnecting in ${_reconnectDelays[i]} s (attempt ${i + 1} of ${_reconnectDelays.length})…');
      await Future<void>.delayed(Duration(seconds: _reconnectDelays[i]));
      if (gen != _generation) return;
      _set(LinkStatus.reconnecting, 'Reconnecting (attempt ${i + 1} of ${_reconnectDelays.length})…');
      log.add(TrafficEntry(TrafficKind.info, 'Reconnect attempt ${i + 1}'));
      try {
        await _establish(LinkStatus.reconnecting);
        if (gen != _generation) return;
        log.add(TrafficEntry(TrafficKind.info, 'Reconnected'));
        return;
      } catch (e) {
        log.add(TrafficEntry(TrafficKind.error, 'Reconnect failed: $e'));
        await _teardown();
        if (gen != _generation) return;
      }
    }
    _set(LinkStatus.error, 'Connection lost and could not reconnect. Check the adapter and connect again.');
  }

  /// Re-reads battery voltage (adapter only, works with ignition off).
  Future<void> refreshVoltage() async {
    final elm = _elm;
    final current = info;
    if (elm == null || current == null) return;
    try {
      final v = await elm.readVoltage();
      info = AdapterInfo(
        identity: current.identity,
        version: current.version,
        deviceDescription: current.deviceDescription,
        protocol: current.protocol,
        protocolDescription: current.protocolDescription,
        protocolAuto: current.protocolAuto,
        voltage: v,
        vehicleResponded: current.vehicleResponded,
        vehicleError: current.vehicleError,
        unsupportedCommands: current.unsupportedCommands,
      );
      notifyListeners();
    } catch (_) {}
  }

  /// Raw command from the terminal. Errors are already in the traffic log.
  Future<void> sendRaw(String command) async {
    final elm = _elm;
    if (elm == null || !isConnected) {
      log.add(TrafficEntry(TrafficKind.error, 'Not connected'));
      return;
    }
    try {
      await elm.send(command, timeout: const Duration(seconds: 10));
    } on ElmTimeoutException {
      // logged by the driver
    } catch (e) {
      log.add(TrafficEntry(TrafficKind.error, e.toString()));
    }
  }

  void _onLinkDropped(Elm327 elm) {
    if (!identical(elm, _elm) || status == LinkStatus.disconnected) return;
    final wasConnected = status == LinkStatus.connected;
    _teardown();
    info = null;
    if (wasConnected && settings.autoReconnect) {
      _reconnect();
    } else {
      _set(LinkStatus.error, 'Connection lost');
    }
  }

  Future<void> _teardown() async {
    final elm = _elm;
    _elm = null;
    if (elm != null) {
      try {
        await elm.close();
      } catch (_) {}
      // Let the last traffic entries through before unsubscribing.
      await Future<void>.delayed(Duration.zero);
    }
    unawaited(_trafficSub?.cancel());
    _trafficSub = null;
  }

  void _set(LinkStatus s, String? msg) {
    status = s;
    message = msg;
    notifyListeners();
  }

  static String _friendly(Object e) => switch (e) {
        TransportException(:final message, :final cause) =>
          cause == null ? message : '$message ($cause)',
        ElmTimeoutException() => 'The adapter did not answer. Check the port, '
            'baud rate, or that the adapter is powered.',
        ElmException(:final message) => message,
        _ => e.toString(),
      };

  @override
  void dispose() {
    _teardown();
    log.dispose();
    super.dispose();
  }
}

/// Bounded list of traffic entries with change notification.
class TrafficLog extends ChangeNotifier {
  static const maxEntries = 5000;
  final List<TrafficEntry> entries = [];
  bool _scheduled = false;

  void add(TrafficEntry e) {
    entries.add(e);
    if (entries.length > maxEntries) {
      entries.removeRange(0, entries.length - maxEntries);
    }
    // Coalesce bursts into one rebuild per frame-ish.
    if (!_scheduled) {
      _scheduled = true;
      Timer(const Duration(milliseconds: 30), () {
        _scheduled = false;
        notifyListeners();
      });
    }
  }

  void clear() {
    entries.clear();
    notifyListeners();
  }

  String export() => entries.map((e) => e.toString()).join('\n');
}
