import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:obd_core/obd_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings.dart';
import 'diagnostics_controller.dart';

/// Owns the live-data store and poller for the current connection, and the
/// user's list of watched PIDs.
class LiveController extends ChangeNotifier {
  LiveController(this.diag) {
    diag.addListener(_onDiagnostics);
    _load();
  }

  final DiagnosticsController diag;

  /// Polling speed-up preferences (batching, response hint).
  AppSettings? appSettings;
  final DataStore store = DataStore();

  /// Watched PIDs in display order, with their polling priority.
  final Map<int, PollPriority> watched = {};

  /// PIDs any ECU supports (plus calculated values whose inputs are all
  /// supported); empty until read.
  Set<int> _supported = {};
  Set<int> get supported => _supported;
  set supported(Set<int> s) {
    _supported = s.isEmpty
        ? s
        : {
            ...s,
            for (final c in calculated?.call() ?? const <CalculatedPid>[])
              if (c.inputs.every(s.contains)) c.id,
          };
  }

  /// Calculated values (set by the calculated-values controller).
  Iterable<CalculatedPid> Function()? calculated;

  /// Re-evaluates which calculated values are supported (after edits).
  void refreshSupported() {
    supported = replaying ? _supported : _liveSupported;
    _apply();
    notifyListeners();
  }

  PidPoller? _poller;
  ObdClient? _client;

  /// Polling was running when the link dropped; restart it on reconnect.
  bool _resume = false;

  /// PIDs wanted per page ("live", "dashboard"); only the active page's PIDs
  /// are polled, so a hidden page doesn't slow the visible one.
  final Map<String, Map<int, PollPriority>> _owners = {};
  String _active = 'live';
  Timer? _ticker;
  int _lastVersion = -1;

  static const _prefsKey = 'live.watched';
  static const defaults = {
    0x0C: PollPriority.high,
    0x0D: PollPriority.high,
    0x11: PollPriority.high,
    0x04: PollPriority.normal,
    0x05: PollPriority.low,
    0x42: PollPriority.low,
  };

  /// Live/Dashboard pages have data to show: a connection or a replay.
  bool get available => _client != null || replaying;
  bool get connected => _client != null;
  bool get polling => _poller?.running ?? false;

  /// Replaying a recording instead of showing live data.
  RecordingPlayer? player;
  String? replayName;
  bool get replaying => player != null;
  Set<int> _liveSupported = {};
  PollerStats get stats => _poller?.stats ?? const PollerStats();
  String? get lastError => _poller?.lastError;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsKey);
    watched.clear();
    if (saved == null) {
      watched.addAll(defaults);
    } else {
      for (final entry in saved) {
        final parts = entry.split(':');
        final pid = int.tryParse(parts.first, radix: 16);
        final prio = PollPriority.values.asNameMap()[parts.length > 1 ? parts[1] : ''];
        if (pid != null && (mode01ById[pid]?.isNumeric == true || isCalculatedPid(pid))) {
          watched[pid] = prio ?? PollPriority.normal;
        }
      }
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKey, [
      for (final e in watched.entries) '${e.key.toRadixString(16)}:${e.value.name}',
    ]);
  }

  void _onDiagnostics() {
    final client = diag.client;
    if (identical(client, _client)) return;
    if (client == null && polling) _resume = true;
    if (client != null && _client != null) _resume = _resume || polling;
    _stopInternal();
    _client = client;
    _liveSupported = {};
    if (!replaying) supported = {};
    if (client != null && !replaying) {
      store.clear();
      client.supportedPids().then((s) {
        if (!identical(client, _client)) return;
        _liveSupported = {for (final v in s.values) ...v};
        if (!replaying) supported = _liveSupported;
        _apply();
        notifyListeners();
        if (_resume) {
          _resume = false;
          start();
        }
      }).catchError((Object _) {});
    }
    notifyListeners();
  }

  void start() {
    final client = _client;
    if (client == null || polling || replaying) return;
    _poller = PidPoller(
      client,
      store,
      maxPidsPerRequest: (appSettings?.batchPids ?? true) ? 6 : 1,
      useResponseHint: appSettings?.responseHint ?? true,
    )..subscribe('active', _subscription);
    _poller!.start();
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      // Repaint at most 20x/s, and only when something changed.
      if (store.version != _lastVersion || !polling) {
        _lastVersion = store.version;
        notifyListeners();
      }
      if (!polling) {
        _ticker?.cancel();
        _ticker = null;
      }
    });
    notifyListeners();
  }

  Future<void> stop() async {
    _resume = false;
    await _poller?.stop();
    _ticker?.cancel();
    _ticker = null;
    notifyListeners();
  }

  void _stopInternal() {
    _poller?.stop();
    _poller = null;
    _ticker?.cancel();
    _ticker = null;
  }

  String get activeOwner => _active;

  /// Sets the PIDs a page needs (the Live page uses [watched]).
  void setOwnerPids(String owner, Map<int, PollPriority> pids) {
    _owners[owner] = Map.of(pids);
    if (owner == _active) _apply();
  }

  /// Polls the PIDs of [owner] from now on (called when the page is shown).
  void setActiveOwner(String owner) {
    if (_active == owner) return;
    _active = owner;
    _apply();
    notifyListeners();
  }

  void _apply() => _poller?.subscribe('active', _subscription);

  /// What the poller should read for the active page: calculated values are
  /// replaced by their input PIDs (highest priority wins).
  Map<int, PollPriority> get _subscription {
    final source = _active == 'live' ? watched : (_owners[_active] ?? const {});
    final calcs = {for (final c in calculated?.call() ?? const <CalculatedPid>[]) c.id: c};
    final out = <int, PollPriority>{};
    void want(int pid, PollPriority p) {
      if (supported.isNotEmpty && !supported.contains(pid)) return;
      final cur = out[pid];
      if (cur == null || p.every < cur.every) out[pid] = p;
    }

    for (final e in source.entries) {
      final c = calcs[e.key];
      if (c != null) {
        for (final input in c.inputs) {
          want(input, e.value);
        }
      } else if (!isCalculatedPid(e.key)) {
        want(e.key, e.value);
      }
    }
    return out;
  }


  void _changed() {
    _apply();
    _save();
    notifyListeners();
  }

  void setWatched(Set<int> pids) {
    watched.removeWhere((pid, _) => !pids.contains(pid));
    for (final pid in pids) {
      watched.putIfAbsent(pid, () => PollPriority.normal);
    }
    _changed();
  }

  void remove(int pid) {
    watched.remove(pid);
    _changed();
  }

  void setPriority(int pid, PollPriority priority) {
    watched[pid] = priority;
    _changed();
  }

  void retry(int pid) {
    _poller?.retry(pid);
    notifyListeners();
  }

  /// Plays [recording] into the store; live polling stops meanwhile.
  Future<void> startReplay(Recording recording, String name) async {
    await stop();
    player?.dispose();
    player = RecordingPlayer(recording, store)..onChanged = notifyListeners;
    replayName = name;
    supported = recording.pids;
    player!.play();
    notifyListeners();
  }

  void stopReplay() {
    player?.dispose();
    player = null;
    replayName = null;
    supported = _liveSupported;
    notifyListeners();
  }

  void clearData() {
    store.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    player?.dispose();
    diag.removeListener(_onDiagnostics);
    _stopInternal();
    super.dispose();
  }
}
