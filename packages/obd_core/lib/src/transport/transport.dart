import 'dart:async';

/// A byte link to an ELM327 adapter (serial, Bluetooth, BLE, TCP, emulator…).
///
/// Implementations only move bytes. Framing on the `>` prompt, command
/// queueing and parsing all live in the ELM327 driver.
abstract class ObdTransport {
  /// Human-readable description, e.g. "TCP 192.168.0.10:35000".
  String get label;

  bool get isOpen;

  /// Bytes received from the adapter. Broadcast stream; valid after [open].
  Stream<List<int>> get incoming;

  /// Completes when the link closes, whether by [close] or by the remote side.
  Future<void> get done;

  Future<void> open();

  Future<void> write(List<int> bytes);

  Future<void> close();
}

/// Helper base class handling the incoming stream and the `done` future.
abstract class BaseTransport implements ObdTransport {
  final StreamController<List<int>> _incoming =
      StreamController<List<int>>.broadcast();
  Completer<void> _done = Completer<void>();
  bool _open = false;

  @override
  bool get isOpen => _open;

  @override
  Stream<List<int>> get incoming => _incoming.stream;

  @override
  Future<void> get done => _done.future;

  /// Subclasses call this once the underlying link is up.
  void markOpen() {
    if (_done.isCompleted) _done = Completer<void>();
    _open = true;
  }

  /// Subclasses call this when bytes arrive.
  void emit(List<int> bytes) {
    if (!_incoming.isClosed) _incoming.add(bytes);
  }

  /// Subclasses call this when the link has closed for any reason.
  void markClosed([Object? error]) {
    _open = false;
    if (!_done.isCompleted) {
      if (error != null) {
        _done.completeError(error);
      } else {
        _done.complete();
      }
    }
  }
}

class TransportException implements Exception {
  TransportException(this.message, [this.cause]);
  final String message;
  final Object? cause;

  @override
  String toString() =>
      cause == null ? 'TransportException: $message' : 'TransportException: $message ($cause)';
}
