import 'dart:async';
import 'dart:convert';

import '../emulator/elm327_emulator.dart';
import 'transport.dart';

/// In-process link to an [Elm327Emulator]: demo mode and tests, no hardware.
class EmulatorTransport extends BaseTransport {
  EmulatorTransport({
    Elm327Emulator? emulator,
    this.latency = const Duration(milliseconds: 35),
  }) : emulator = emulator ?? Elm327Emulator();

  final Elm327Emulator emulator;

  /// Simulated round-trip time per command (a Bluetooth adapter is ~30-60 ms).
  final Duration latency;

  final StringBuffer _line = StringBuffer();
  static const _minDelay = Duration(milliseconds: 1);

  @override
  String get label => 'Demo (built-in emulator)';

  @override
  Future<void> open() async {
    markOpen();
  }

  @override
  Future<void> write(List<int> bytes) async {
    if (!isOpen) throw TransportException('Not connected');
    for (final ch in latin1.decode(bytes, allowInvalid: true).split('')) {
      if (ch == '\r') {
        final command = _line.toString();
        _line.clear();
        final response = emulator.process(command);
        final delay = emulator.lastCommandWasReset
            ? latency + const Duration(milliseconds: 400)
            : latency;
        // Always a timer like real I/O (a microtask would never let a tight
        // polling loop yield), and at least 1 ms: chains of zero-delay timers
        // can starve other timers.
        Timer(delay < _minDelay ? _minDelay : delay, () => _deliver(response));
      } else if (ch != '\n') {
        _line.write(ch);
      }
    }
  }

  void _deliver(String response) {
    if (isOpen) emit(latin1.encode(response));
  }

  @override
  Future<void> close() async {
    markClosed();
  }
}
