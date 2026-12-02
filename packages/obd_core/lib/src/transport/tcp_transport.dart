import 'dart:async';
import 'dart:io';

import 'transport.dart';

/// Wi-Fi ELM327 adapters (usually 192.168.0.10:35000) and TCP emulators.
class TcpTransport extends BaseTransport {
  TcpTransport({
    required this.host,
    this.port = 35000,
    this.connectTimeout = const Duration(seconds: 5),
  });

  final String host;
  final int port;
  final Duration connectTimeout;

  Socket? _socket;
  StreamSubscription<List<int>>? _sub;

  @override
  String get label => 'Wi-Fi/TCP $host:$port';

  @override
  Future<void> open() async {
    if (isOpen) return;
    try {
      final socket = await Socket.connect(host, port, timeout: connectTimeout);
      socket.setOption(SocketOption.tcpNoDelay, true);
      _socket = socket;
      markOpen();
      _sub = socket.listen(
        emit,
        onError: (Object e) {
          _cleanup();
          markClosed(TransportException('Socket error', e));
        },
        onDone: () {
          _cleanup();
          markClosed();
        },
        cancelOnError: true,
      );
    } on SocketException catch (e) {
      throw TransportException('Cannot connect to $host:$port', e.message);
    } on TimeoutException {
      throw TransportException('Timed out connecting to $host:$port');
    }
  }

  @override
  Future<void> write(List<int> bytes) async {
    final socket = _socket;
    if (socket == null || !isOpen) {
      throw TransportException('Not connected');
    }
    socket.add(bytes);
  }

  @override
  Future<void> close() async {
    final socket = _socket;
    _cleanup();
    if (socket != null) {
      try {
        await socket.close();
      } catch (_) {}
      socket.destroy();
    }
    markClosed();
  }

  void _cleanup() {
    _sub?.cancel();
    _sub = null;
    _socket = null;
  }
}
