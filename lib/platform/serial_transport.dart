import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_libserialport/flutter_libserialport.dart';
import 'package:obd_core/obd_core.dart';

/// A serial port as listed for the user.
class SerialPortEntry {
  SerialPortEntry(this.name, this.description);
  final String name;
  final String description;
}

/// USB-serial adapters, and Bluetooth Classic adapters once the OS has paired
/// them (Windows COMx, macOS /dev/cu.*, Linux /dev/rfcomm*). Desktop only;
/// Android USB comes in milestone 5.
class SerialTransport extends BaseTransport {
  SerialTransport({required this.portName, this.baudRate = 38400});

  final String portName;
  final int baudRate;

  SerialPort? _port;
  SerialPortReader? _reader;
  StreamSubscription<Uint8List>? _sub;

  static bool get isSupported =>
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  static const baudRates = [9600, 38400, 57600, 115200, 230400, 500000];

  static List<SerialPortEntry> listPorts() {
    if (!isSupported) return const [];
    final result = <SerialPortEntry>[];
    for (final name in SerialPort.availablePorts) {
      var description = '';
      final port = SerialPort(name);
      try {
        description = [port.description, port.manufacturer]
            .whereType<String>()
            .where((s) => s.isNotEmpty)
            .join(' · ');
      } catch (_) {
        // Some ports (e.g. rfcomm) cannot report details.
      } finally {
        port.dispose();
      }
      result.add(SerialPortEntry(name, description));
    }
    return result;
  }

  @override
  String get label => 'Serial $portName @ $baudRate';

  @override
  Future<void> open() async {
    if (isOpen) return;
    final port = SerialPort(portName);
    if (!port.openReadWrite()) {
      final err = SerialPort.lastError;
      port.dispose();
      throw TransportException('Cannot open $portName', err?.message);
    }
    final config = SerialPortConfig()
      ..baudRate = baudRate
      ..bits = 8
      ..stopBits = 1
      ..parity = SerialPortParity.none
      ..setFlowControl(SerialPortFlowControl.none);
    port.config = config;
    config.dispose();

    _port = port;
    _reader = SerialPortReader(port);
    markOpen();
    _sub = _reader!.stream.listen(
      emit,
      onError: (Object e) {
        _cleanup();
        markClosed(TransportException('Serial error on $portName', e));
      },
      onDone: () {
        _cleanup();
        markClosed();
      },
    );
  }

  @override
  Future<void> write(List<int> bytes) async {
    final port = _port;
    if (port == null || !isOpen) throw TransportException('Not connected');
    final written = port.write(Uint8List.fromList(bytes), timeout: 1000);
    if (written != bytes.length) {
      throw TransportException('Short write on $portName ($written/${bytes.length})');
    }
  }

  @override
  Future<void> close() async {
    _cleanup();
    markClosed();
  }

  void _cleanup() {
    _sub?.cancel();
    _sub = null;
    _reader?.close();
    _reader = null;
    final port = _port;
    _port = null;
    if (port != null) {
      try {
        port.close();
      } catch (_) {}
      port.dispose();
    }
  }
}
