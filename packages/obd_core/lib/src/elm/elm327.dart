import 'dart:async';
import 'dart:convert';

import '../transport/transport.dart';
import 'adapter_info.dart';
import 'elm_errors.dart';
import 'protocols.dart';
import 'traffic.dart';

/// One completed command/response exchange.
class ElmResponse {
  ElmResponse({
    required this.command,
    required this.lines,
    required this.raw,
    required this.elapsed,
    this.error,
  });

  final String command;

  /// Reply lines with echo, blank lines and status lines (SEARCHING...)
  /// removed.
  final List<String> lines;

  /// Everything the adapter sent before the `>` prompt, unmodified.
  final String raw;

  final Duration elapsed;

  /// Set when one of the lines is an ELM error reply.
  final ElmError? error;

  bool get ok => error == null;

  /// Lines that are not error replies.
  List<String> get dataLines =>
      lines.where((l) => ElmError.classify(l) == null).toList();

  String get text => lines.join('\n');

  ElmResponse throwIfError() {
    if (error != null) {
      throw ElmException(error!.explanation, error: error, command: command);
    }
    return this;
  }

  @override
  String toString() => '$command -> ${lines.join(' | ')}';
}

/// ELM327 driver: owns the transport, serialises commands (one in flight),
/// frames replies on the `>` prompt and runs the init sequence.
class Elm327 {
  Elm327(this.transport);

  final ObdTransport transport;

  final _traffic = StreamController<TrafficEntry>.broadcast();
  final StringBuffer _rx = StringBuffer();
  Completer<String>? _pending;
  Future<void> _queue = Future<void>.value();
  StreamSubscription<List<int>>? _sub;
  bool _closed = false;

  static const defaultTimeout = Duration(seconds: 3);
  static const resetTimeout = Duration(seconds: 6);

  /// The first OBD request triggers a protocol search, which takes up to
  /// ~15 s on old ISO 9141 / KWP cars.
  static const searchTimeout = Duration(seconds: 20);

  /// All TX/RX traffic plus informational messages, for the terminal/log.
  Stream<TrafficEntry> get traffic => _traffic.stream;

  bool get isOpen => transport.isOpen && !_closed;

  /// Opens the transport and starts listening. Does not send anything.
  Future<void> open() async {
    _closed = false;
    _log(TrafficKind.info, 'Opening ${transport.label}');
    await transport.open();
    _sub = transport.incoming.listen(_onBytes);
    transport.done.then((_) => _onLinkClosed(null), onError: _onLinkClosed);
    _log(TrafficKind.info, 'Link open');
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    unawaited(_sub?.cancel());
    _sub = null;
    _failPending(ElmException('Connection closed'));
    await transport.close();
    _log(TrafficKind.info, 'Link closed');
  }

  void _onLinkClosed(Object? error) {
    if (_closed) return;
    _closed = true;
    _sub?.cancel();
    _sub = null;
    _log(TrafficKind.error,
        error == null ? 'Connection lost' : 'Connection lost: $error');
    _failPending(ElmException('Connection lost'));
  }

  void _failPending(Object error) {
    final p = _pending;
    _pending = null;
    if (p != null && !p.isCompleted) p.completeError(error);
  }

  void _onBytes(List<int> bytes) {
    // Some clones emit NUL bytes; drop them and any non-printing junk except CR/LF.
    final text = latin1
        .decode(bytes, allowInvalid: true)
        .replaceAll(RegExp(r'[\x00-\x09\x0B\x0C\x0E-\x1F]'), '');
    _rx.write(text);

    var buffer = _rx.toString();
    var idx = buffer.indexOf('>');
    while (idx >= 0) {
      final reply = buffer.substring(0, idx);
      buffer = buffer.substring(idx + 1);
      final p = _pending;
      if (p != null && !p.isCompleted) {
        _pending = null;
        p.complete(reply);
      } else if (reply.trim().isNotEmpty) {
        _log(TrafficKind.info, 'Unsolicited: ${reply.trim()}');
      }
      idx = buffer.indexOf('>');
    }
    _rx
      ..clear()
      ..write(buffer);
  }

  /// Queues [command] (without the trailing CR) and returns its reply.
  ///
  /// Never throws for ELM error replies such as `NO DATA`; check
  /// [ElmResponse.error] or call [ElmResponse.throwIfError]. Throws
  /// [ElmTimeoutException] when no prompt arrives and [ElmException] when the
  /// link is closed.
  Future<ElmResponse> send(String command, {Duration timeout = defaultTimeout}) {
    final result = Completer<ElmResponse>();
    _queue = _queue.then((_) async {
      try {
        result.complete(await _execute(command.trim(), timeout));
      } catch (e, st) {
        result.completeError(e, st);
      }
    });
    return result.future;
  }

  Future<ElmResponse> _execute(String command, Duration timeout) async {
    if (!isOpen) throw ElmException('Not connected', command: command);

    final stale = _rx.toString().trim();
    if (stale.isNotEmpty) _log(TrafficKind.info, 'Discarded: $stale');
    _rx.clear();

    final pending = Completer<String>();
    _pending = pending;
    final sw = Stopwatch()..start();
    _log(TrafficKind.tx, command);
    await transport.write(latin1.encode('$command\r'));

    String raw;
    try {
      raw = await pending.future.timeout(timeout);
    } on TimeoutException {
      if (identical(_pending, pending)) _pending = null;
      _log(TrafficKind.error, 'Timeout after ${timeout.inMilliseconds} ms');
      // Let a late reply arrive and be discarded rather than confuse the next
      // command.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      _rx.clear();
      throw ElmTimeoutException(command, timeout);
    }
    sw.stop();

    final lines = _cleanLines(command, raw);
    ElmError? error;
    for (final line in lines) {
      error ??= ElmError.classify(line);
    }
    for (final line in lines) {
      _log(error != null && ElmError.classify(line) != null
          ? TrafficKind.error
          : TrafficKind.rx, line);
    }
    if (lines.isEmpty) _log(TrafficKind.rx, '(empty)');
    return ElmResponse(
      command: command,
      lines: lines,
      raw: raw,
      elapsed: sw.elapsed,
      error: error,
    );
  }

  static List<String> _cleanLines(String command, String raw) {
    final normalisedCmd = command.replaceAll(' ', '').toUpperCase();
    final lines = raw
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    // Strip the echo (present until ATE0 takes effect).
    if (lines.isNotEmpty &&
        lines.first.replaceAll(' ', '').toUpperCase() == normalisedCmd) {
      lines.removeAt(0);
    }
    lines.removeWhere((l) {
      final u = l.toUpperCase();
      return u == 'SEARCHING...' ||
          (u.startsWith('BUS INIT') && u.endsWith('OK'));
    });
    return lines;
  }

  /// Resets and configures the adapter, then probes the vehicle.
  ///
  /// The adapter is usable even when the vehicle does not answer
  /// ([AdapterInfo.vehicleResponded] is false), e.g. with the ignition off.
  Future<AdapterInfo> initialize({ObdProtocol protocol = ObdProtocol.auto}) async {
    final unsupported = <String>{};

    _log(TrafficKind.info, 'Initialising adapter');
    final reset = await send('ATZ', timeout: resetTimeout);
    var identity = AdapterInfo.parseIdentity(reset.lines);
    if (identity == null) {
      // Some adapters answer ATZ with nothing useful; ask explicitly.
      final ati = await send('ATI');
      identity = AdapterInfo.parseIdentity(ati.lines);
    }
    if (identity == null) {
      throw ElmException('No ELM327 found on ${transport.label}');
    }

    // Required settings: the driver depends on these.
    for (final cmd in const ['ATE0', 'ATL0']) {
      final r = await send(cmd);
      if (!r.ok) throw ElmException('Adapter rejected $cmd', command: cmd);
    }
    // Optional settings: clones may reject some of them.
    for (final cmd in const ['ATS0', 'ATH1']) {
      final r = await send(cmd);
      if (!r.ok) unsupported.add(cmd);
    }
    final at2 = await send('ATAT2');
    if (!at2.ok) {
      unsupported.add('ATAT2');
      final at1 = await send('ATAT1');
      if (!at1.ok) unsupported.add('ATAT1');
    }

    String? description;
    final at1 = await send('AT@1');
    if (at1.ok && at1.lines.isNotEmpty) {
      description = at1.lines.first;
    } else {
      unsupported.add('AT@1');
    }

    (await send('ATSP${protocol.code}')).throwIfError();

    // Probe the vehicle. This also triggers the protocol search.
    var vehicleResponded = false;
    String? vehicleError;
    try {
      final probe = await send('0100', timeout: searchTimeout);
      vehicleResponded = probe.ok && probe.dataLines.isNotEmpty;
      if (!vehicleResponded) {
        vehicleError = probe.error?.explanation ?? 'No answer from the vehicle';
      }
    } on ElmTimeoutException {
      vehicleError = 'The vehicle did not answer in time';
    }

    ObdProtocol? found;
    var auto = false;
    String? protocolDescription;
    final dpn = await send('ATDPN');
    if (dpn.ok && dpn.lines.isNotEmpty) {
      (found, auto) = ObdProtocol.parseDpn(dpn.lines.first);
    }
    final dp = await send('ATDP');
    if (dp.ok && dp.lines.isNotEmpty) protocolDescription = dp.lines.first;

    final voltage = await readVoltage();

    final info = AdapterInfo(
      identity: identity.$1,
      version: identity.$2,
      deviceDescription: description,
      protocol: found,
      protocolDescription: protocolDescription,
      protocolAuto: auto,
      voltage: voltage,
      vehicleResponded: vehicleResponded,
      vehicleError: vehicleError,
      unsupportedCommands: unsupported,
    );
    _log(
        TrafficKind.info,
        'Ready: ${info.identity}, '
        '${protocolDescription ?? found?.description ?? 'protocol unknown'}'
        '${vehicleResponded ? '' : ' (vehicle not responding)'}');
    return info;
  }

  /// Battery voltage at the OBD port, or null if the adapter cannot tell.
  Future<double?> readVoltage() async {
    final rv = await send('ATRV');
    if (!rv.ok || rv.lines.isEmpty) return null;
    return AdapterInfo.parseVoltage(rv.lines.first);
  }

  void _log(TrafficKind kind, String text) {
    if (!_traffic.isClosed) _traffic.add(TrafficEntry(kind, text));
  }

  /// Releases the traffic stream. Call after [close] when discarding the driver.
  Future<void> dispose() async {
    await close();
    await _traffic.close();
  }
}
