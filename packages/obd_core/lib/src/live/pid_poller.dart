import 'dart:async';
import 'dart:math' as math;

import '../elm/elm_errors.dart';
import '../obd/obd_client.dart';
import '../obd/obd_message.dart';
import '../obd/pids.dart';
import 'data_store.dart';

/// How often a PID is polled: every cycle, every 2nd, or every 8th.
enum PollPriority {
  high(1, 'High'),
  normal(2, 'Normal'),
  low(8, 'Low');

  const PollPriority(this.every, this.label);
  final int every;
  final String label;
}

class PollerStats {
  const PollerStats({
    this.requestsPerSecond = 0,
    this.samplesPerSecond = 0,
    this.averageRoundTrip = Duration.zero,
    this.timeouts = 0,
    this.unavailable = const {},
    this.batching = true,
    this.responseHint = true,
  });

  final double requestsPerSecond;
  final double samplesPerSecond;
  final Duration averageRoundTrip;
  final int timeouts;

  /// PIDs dropped after repeatedly returning no data.
  final Set<int> unavailable;

  /// Whether multi-PID requests are in use (disabled if the ECU rejects them).
  final bool batching;

  /// Whether the response-count hint is in use (disabled if the adapter
  /// mishandles it).
  final bool responseHint;
}

/// Polls subscribed Mode 01 PIDs as fast as the link allows and writes the
/// decoded values to a [DataStore].
///
/// Speed-ups, each disabled automatically when the vehicle or adapter
/// misbehaves:
/// - PIDs are de-duplicated across subscribers.
/// - On CAN, up to 6 PIDs share one request.
/// - When a single ECU will answer with a single frame, the expected response
///   count is appended (`010C1`) so the ELM327 returns without waiting for its
///   timeout.
class PidPoller {
  PidPoller(
    this.client,
    this.store, {
    this.maxPidsPerRequest = 6,
    bool useResponseHint = true,
    this.timeout = const Duration(seconds: 2),
    this.failuresBeforeDrop = 5,
  }) : _hintEnabled = useResponseHint;

  final ObdClient client;
  final DataStore store;
  final int maxPidsPerRequest;
  final Duration timeout;
  final int failuresBeforeDrop;

  final Map<String, Map<int, PollPriority>> _subscriptions = {};
  final Map<int, int> _failures = {};
  final Set<int> _unavailable = {};
  bool _hintEnabled;
  bool _batchingEnabled = true;

  bool _running = false;
  bool _paused = false;
  Completer<void>? _stopped;
  String? lastError;

  // Rolling statistics over the last few seconds.
  final List<(double t, int samples, int micros)> _events = [];
  int _timeouts = 0;
  static const _statsWindow = 3.0;

  bool get running => _running;
  bool get paused => _paused;

  /// Replaces the PIDs [owner] wants (e.g. one chart). Empty map removes it.
  void subscribe(String owner, Map<int, PollPriority> pids) {
    if (pids.isEmpty) {
      _subscriptions.remove(owner);
    } else {
      _subscriptions[owner] = Map.of(pids);
    }
  }

  void unsubscribe(String owner) => _subscriptions.remove(owner);

  /// Union of all subscriptions; the highest priority wins.
  Map<int, PollPriority> get effective {
    final out = <int, PollPriority>{};
    for (final sub in _subscriptions.values) {
      for (final e in sub.entries) {
        final current = out[e.key];
        if (current == null || e.value.every < current.every) out[e.key] = e.value;
      }
    }
    return out;
  }

  PollerStats get stats {
    final now = store.now;
    _events.removeWhere((e) => e.$1 < now - _statsWindow);
    final requests = _events.length;
    final samples = _events.fold(0, (s, e) => s + e.$2);
    final micros = _events.fold(0, (s, e) => s + e.$3);
    final span = _events.isEmpty ? _statsWindow : math.max(0.5, math.min(_statsWindow, now - _events.first.$1));
    return PollerStats(
      requestsPerSecond: requests / span,
      samplesPerSecond: samples / span,
      averageRoundTrip: requests == 0 ? Duration.zero : Duration(microseconds: micros ~/ requests),
      timeouts: _timeouts,
      unavailable: Set.unmodifiable(_unavailable),
      batching: _batchingEnabled,
      responseHint: _hintEnabled,
    );
  }

  /// Gives a PID another chance after it was dropped.
  void retry(int pid) {
    _unavailable.remove(pid);
    _failures.remove(pid);
  }

  void start() {
    if (_running) return;
    _running = true;
    _paused = false;
    lastError = null;
    _stopped = Completer<void>();
    unawaited(_loop());
  }

  /// Stops after the request in flight completes.
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    await _stopped?.future;
  }

  /// Temporarily stop sending requests (e.g. while the user runs a command).
  void pause() => _paused = true;
  void resume() => _paused = false;

  Future<void> _loop() async {
    try {
      final supported = await client.supportedPids();
      var cycle = 0;
      while (_running) {
        if (_paused) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          continue;
        }
        final due = [
          for (final e in effective.entries)
            if (cycle % e.value.every == 0 && !_unavailable.contains(e.key) && mode01ById[e.key]?.isNumeric == true)
              e,
        ]..sort((a, b) => a.value.every.compareTo(b.value.every));
        cycle++;
        if (due.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          continue;
        }
        for (final batch in _batches([for (final e in due) e.key], supported)) {
          if (!_running) break;
          await _poll(batch, supported);
        }
      }
    } on ElmException catch (e) {
      lastError = e.message;
    } catch (e) {
      lastError = e.toString();
    } finally {
      _running = false;
      _stopped?.complete();
    }
  }

  /// Groups PIDs answered by the same set of ECUs, in chunks that fit one
  /// request.
  List<List<int>> _batches(List<int> pids, Map<String, Set<int>> supported) {
    final isCan = client.protocol?.isCan ?? false;
    final size = (isCan && _batchingEnabled) ? maxPidsPerRequest : 1;
    final groups = <String, List<int>>{};
    for (final pid in pids) {
      final ecus = [for (final e in supported.entries) if (e.value.contains(pid)) e.key]..sort();
      groups.putIfAbsent(ecus.join(','), () => []).add(pid);
    }
    return [
      for (final g in groups.values)
        for (var i = 0; i < g.length; i += size) g.sublist(i, math.min(i + size, g.length)),
    ];
  }

  bool _canUseHint(List<int> batch, Map<String, Set<int>> supported) {
    if (!_hintEnabled || !(client.protocol?.isCan ?? false)) return false;
    final ecus = supported.entries.where((e) => batch.any(e.value.contains)).length;
    if (ecus != 1) return false;
    // Only single-frame answers: service byte + (PID + data) per PID <= 7.
    final payload = 1 + batch.fold(0, (s, p) => s + 1 + (pidDataLength(p) ?? 8));
    return payload <= 7;
  }

  String _command(List<int> batch, {required bool hint}) =>
      '01${batch.map((p) => p.toRadixString(16).padLeft(2, '0').toUpperCase()).join()}${hint ? '1' : ''}';

  Future<void> _poll(List<int> batch, Map<String, Set<int>> supported) async {
    final hint = _canUseHint(batch, supported);
    var responses = await _request(_command(batch, hint: hint));

    if (responses != null && responses.isEmpty && hint) {
      // Some clones mishandle the count digit; retry plainly.
      final plain = await _request(_command(batch, hint: false));
      if (plain != null && plain.isNotEmpty) {
        _hintEnabled = false;
        responses = plain;
      }
    }
    if (responses != null && responses.isEmpty && batch.length > 1) {
      // Some ECUs reject multi-PID requests; poll one by one from now on.
      var anyIndividual = false;
      for (final pid in batch) {
        final single = await _request(_command([pid], hint: false));
        if (single != null && single.isNotEmpty) anyIndividual = true;
        _record([pid], single ?? const [], supported);
      }
      if (anyIndividual) _batchingEnabled = false;
      return;
    }
    if (responses == null) return; // timeout
    _record(batch, responses, supported);
  }

  /// Sends one request; null on timeout.
  Future<List<EcuResponse>?> _request(String command) async {
    final sw = Stopwatch()..start();
    try {
      final r = await client.query(command, timeout: timeout);
      _events.add((store.now, 0, sw.elapsedMicroseconds));
      return r;
    } on ElmTimeoutException {
      _timeouts++;
      _events.add((store.now, 0, sw.elapsedMicroseconds));
      return null;
    } on ElmException catch (e) {
      // Adapter error replies (?, CAN ERROR, BUFFER FULL...) are not fatal;
      // a closed link (no error code) is.
      if (e.error == null) rethrow;
      _events.add((store.now, 0, sw.elapsedMicroseconds));
      return const [];
    }
  }

  void _record(List<int> batch, List<EcuResponse> responses, Map<String, Set<int>> supported) {
    final t = store.now;
    var samples = 0;
    // ECU -> PID -> bytes
    final byEcu = <String, Map<int, List<int>>>{
      for (final r in responses)
        if (r.serviceId == 0x41) r.ecu: splitPidPayload(r.data),
    };
    for (final pid in batch) {
      List<int>? bytes;
      // Prefer an ECU that claims to support the PID.
      for (final e in byEcu.entries) {
        if (e.value.containsKey(pid) && (supported[e.key]?.contains(pid) ?? false)) {
          bytes = e.value[pid];
          break;
        }
      }
      bytes ??= byEcu.values.map((m) => m[pid]).whereType<List<int>>().firstOrNull;
      final def = mode01ById[pid];
      if (bytes == null || def?.decode == null) {
        final f = (_failures[pid] ?? 0) + 1;
        _failures[pid] = f;
        if (f >= failuresBeforeDrop) _unavailable.add(pid);
        continue;
      }
      _failures.remove(pid);
      store.add(pid, def!.decode!(bytes), t);
      samples++;
    }
    if (_events.isNotEmpty) {
      final last = _events.removeLast();
      _events.add((last.$1, last.$2 + samples, last.$3));
    }
  }
}
