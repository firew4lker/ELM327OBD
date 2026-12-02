import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:obd_core/obd_core.dart';

/// Bluetooth Classic (RFCOMM / serial port profile) straight from the app on
/// Linux: a kernel RFCOMM socket opened through libc, like OBD Auto Doctor
/// does. No `rfcomm bind`, no root, no prior pairing (if the adapter asks for
/// a PIN, the desktop's Bluetooth agent prompts for it).
class LinuxRfcommTransport extends BaseTransport {
  LinuxRfcommTransport({required this.address, this.name, this.channel});

  final String address;
  final String? name;

  /// RFCOMM channel; null tries 1, then 2 and 3 if refused.
  final int? channel;

  int _fd = -1;
  ReceivePort? _rx;

  static bool get isSupported => Platform.isLinux;

  @override
  String get label => 'Bluetooth ${name ?? address}';

  @override
  Future<void> open() async {
    if (isOpen) return;
    final bytes = parseBdAddr(address);
    final channels = channel != null ? [channel!] : const [1, 2, 3];
    String? lastError;
    for (final ch in channels) {
      // connect() blocks for up to ~10 s (paging, PIN prompt): own isolate.
      final r = await Isolate.run(() => _connectBlocking(bytes, ch));
      if (r.fd >= 0) {
        _fd = r.fd;
        break;
      }
      lastError = r.error;
      // Only "connection refused" means: wrong channel, try the next one.
      if (r.errno != _econnrefused) break;
    }
    if (_fd < 0) {
      throw TransportException('Cannot connect to ${name ?? address}', lastError);
    }
    await _start();
  }

  /// Uses an already-connected socket (tests use a Unix socket pair).
  @visibleForTesting
  Future<void> attachFd(int fd) async {
    _fd = fd;
    await _start();
  }

  Future<void> _start() async {
    final rx = ReceivePort();
    _rx = rx;
    // The reader exits by itself once read() returns (EOF after shutdown).
    await Isolate.spawn(_readLoop, (rx.sendPort, _fd));
    rx.listen((msg) {
      if (msg is TransferableTypedData) {
        emit(msg.materialize().asUint8List());
      } else {
        // Reader finished: link dropped or closed.
        _cleanup();
        markClosed(msg is String ? TransportException('Bluetooth link lost', msg) : null);
      }
    });
    markOpen();
  }

  @override
  Future<void> write(List<int> bytes) async {
    if (_fd < 0 || !isOpen) throw TransportException('Not connected');
    final buf = malloc<Uint8>(bytes.length);
    try {
      buf.asTypedList(bytes.length).setAll(0, bytes);
      var off = 0;
      while (off < bytes.length) {
        final n = _Libc.instance.write(_fd, buf + off, bytes.length - off);
        if (n < 0) throw TransportException('Bluetooth write failed', _Libc.instance.lastError());
        off += n;
      }
    } finally {
      malloc.free(buf);
    }
  }

  @override
  Future<void> close() async {
    _cleanup();
    markClosed();
  }

  void _cleanup() {
    final fd = _fd;
    _fd = -1;
    if (fd >= 0) {
      // shutdown() wakes the reader blocked in read(); then close.
      _Libc.instance.shutdown(fd, 2);
      _Libc.instance.close(fd);
    }
    _rx?.close();
    _rx = null;
  }
}

/// "88:18:56:68:98:EB" -> the 6 bytes in Bluetooth (little-endian) order.
List<int> parseBdAddr(String address) {
  final parts = address.trim().split(':');
  if (parts.length != 6) throw FormatException('Not a Bluetooth address: $address');
  final bytes = [for (final p in parts) int.parse(p, radix: 16)];
  if (bytes.any((b) => b < 0 || b > 255)) throw FormatException('Not a Bluetooth address: $address');
  return bytes.reversed.toList();
}

bool isBdAddr(String s) => RegExp(r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$').hasMatch(s.trim());

/// struct sockaddr_rc { sa_family_t family; bdaddr_t bdaddr; uint8_t channel; }
/// = 2 + 6 + 1 bytes, padded to 10.
Uint8List sockaddrRc(List<int> bdaddrLE, int channel) {
  final b = Uint8List(10);
  ByteData.sublistView(b).setUint16(0, _afBluetooth, Endian.host);
  b.setRange(2, 8, bdaddrLE);
  b[8] = channel;
  return b;
}

const _afBluetooth = 31;
const _sockStream = 1;
const _btprotoRfcomm = 3;
const _econnrefused = 111;

class _ConnectResult {
  const _ConnectResult(this.fd, this.errno, this.error);
  final int fd;
  final int errno;
  final String? error;
}

_ConnectResult _connectBlocking(List<int> bdaddrLE, int channel) {
  final libc = _Libc.instance;
  final fd = libc.socket(_afBluetooth, _sockStream, _btprotoRfcomm);
  if (fd < 0) {
    final e = libc.errno();
    return _ConnectResult(-1, e, libc.describe(e));
  }
  final addr = sockaddrRc(bdaddrLE, channel);
  final p = malloc<Uint8>(addr.length);
  try {
    p.asTypedList(addr.length).setAll(0, addr);
    if (libc.connect(fd, p, addr.length) != 0) {
      final e = libc.errno();
      final msg = '${libc.describe(e)} (channel $channel)';
      libc.close(fd);
      return _ConnectResult(-1, e, msg);
    }
    return _ConnectResult(fd, 0, null);
  } finally {
    malloc.free(p);
  }
}

/// Reader isolate: blocking read() until EOF or error.
void _readLoop((SendPort, int) args) {
  final (port, fd) = args;
  final libc = _Libc.instance;
  final buf = malloc<Uint8>(1024);
  try {
    while (true) {
      final n = libc.read(fd, buf, 1024);
      if (n > 0) {
        port.send(TransferableTypedData.fromList([Uint8List.fromList(buf.asTypedList(n))]));
      } else {
        port.send(n == 0 ? null : libc.lastError());
        return;
      }
    }
  } finally {
    malloc.free(buf);
  }
}

class _Libc {
  _Libc._(DynamicLibrary l)
      : socket = l.lookupFunction<Int32 Function(Int32, Int32, Int32), int Function(int, int, int)>('socket'),
        connect = l.lookupFunction<Int32 Function(Int32, Pointer<Uint8>, Uint32), int Function(int, Pointer<Uint8>, int)>('connect'),
        read = l.lookupFunction<IntPtr Function(Int32, Pointer<Uint8>, IntPtr), int Function(int, Pointer<Uint8>, int)>('read'),
        write = l.lookupFunction<IntPtr Function(Int32, Pointer<Uint8>, IntPtr), int Function(int, Pointer<Uint8>, int)>('write'),
        close = l.lookupFunction<Int32 Function(Int32), int Function(int)>('close'),
        shutdown = l.lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>('shutdown'),
        _errnoLocation = l.lookupFunction<Pointer<Int32> Function(), Pointer<Int32> Function()>('__errno_location'),
        _strerror = l.lookupFunction<Pointer<Utf8> Function(Int32), Pointer<Utf8> Function(int)>('strerror');

  static final _Libc instance = _Libc._(DynamicLibrary.open('libc.so.6'));

  final int Function(int, int, int) socket;
  final int Function(int, Pointer<Uint8>, int) connect;
  final int Function(int, Pointer<Uint8>, int) read;
  final int Function(int, Pointer<Uint8>, int) write;
  final int Function(int) close;
  final int Function(int, int) shutdown;
  final Pointer<Int32> Function() _errnoLocation;
  final Pointer<Utf8> Function(int) _strerror;

  int errno() => _errnoLocation().value;
  String describe(int e) => _strerror(e).toDartString();
  String lastError() => describe(errno());
}

/// Test helper: a connected pair of Unix stream sockets.
@visibleForTesting
(int, int) unixSocketPair() {
  final l = DynamicLibrary.open('libc.so.6');
  final sp = l.lookupFunction<Int32 Function(Int32, Int32, Int32, Pointer<Int32>), int Function(int, int, int, Pointer<Int32>)>(
      'socketpair');
  final fds = malloc<Int32>(2);
  try {
    if (sp(1 /* AF_UNIX */, _sockStream, 0, fds) != 0) throw StateError('socketpair failed');
    return (fds[0], fds[1]);
  } finally {
    malloc.free(fds);
  }
}

/// Test helpers: raw read/write on a file descriptor.
@visibleForTesting
int rawWrite(int fd, List<int> bytes) {
  final p = malloc<Uint8>(bytes.length);
  try {
    p.asTypedList(bytes.length).setAll(0, bytes);
    return _Libc.instance.write(fd, p, bytes.length);
  } finally {
    malloc.free(p);
  }
}

@visibleForTesting
Uint8List rawRead(int fd, int max) {
  final p = malloc<Uint8>(max);
  try {
    final n = _Libc.instance.read(fd, p, max);
    return n <= 0 ? Uint8List(0) : Uint8List.fromList(p.asTypedList(n));
  } finally {
    malloc.free(p);
  }
}

@visibleForTesting
void rawClose(int fd) => _Libc.instance.close(fd);
