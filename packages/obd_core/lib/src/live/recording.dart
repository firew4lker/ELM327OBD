import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../obd/pids.dart';
import 'data_store.dart';

/// One recorded value.
class RecSample {
  const RecSample(this.t, this.pid, this.value);

  /// Seconds since the recording started.
  final double t;
  final int pid;
  final double value;
}

/// A loaded recording.
class Recording {
  Recording({required this.meta, required this.samples});

  /// Header fields (started, vin, adapter, protocol, ...).
  final Map<String, String> meta;

  /// Sorted by time.
  final List<RecSample> samples;

  double get duration => samples.isEmpty ? 0 : samples.last.t;
  Set<int> get pids => {for (final s in samples) s.pid};

  DateTime? get startedAt => DateTime.tryParse(meta['started'] ?? '');

  /// Index of the first sample with time >= [t].
  int indexAt(double t) {
    var lo = 0, hi = samples.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (samples[mid].t < t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}

/// CSV log format (one value per line, so PIDs polled at different rates
/// don't leave empty cells):
///
///     # ELM327 OBD recording v1
///     # started: 2026-12-02T16:40:00.000+02:00
///     # vin: 1HGCM82633A004352
///     time_s,pid,name,value,unit
///     0.123,0C,Engine RPM,812.5,rpm
class RecordingFormat {
  static const magic = '# ELM327 OBD recording v1';
  static const header = 'time_s,pid,name,value,unit';

  static String _field(String s) =>
      s.contains(RegExp(r'[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;

  static String line(RecSample s) {
    final def = pidDefOf(s.pid);
    final hex = s.pid.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '${s.t.toStringAsFixed(3)},$hex,${_field(def?.name ?? 'PID $hex')},'
        '${_num(s.value)},${_field(def?.unit ?? '')}';
  }

  static String _num(double v) {
    final s = v.toStringAsFixed(4);
    // Trim trailing zeros: 812.5000 -> 812.5, 14.0000 -> 14
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }

  /// Splits one CSV line, honouring double-quoted fields.
  static List<String> splitCsv(String line) {
    final out = <String>[];
    final b = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (quoted) {
        if (c == '"') {
          if (i + 1 < line.length && line[i + 1] == '"') {
            b.write('"');
            i++;
          } else {
            quoted = false;
          }
        } else {
          b.write(c);
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == ',') {
        out.add(b.toString());
        b.clear();
      } else {
        b.write(c);
      }
    }
    out.add(b.toString());
    return out;
  }

  /// Parses a recording. Malformed lines are skipped, so a log cut short by
  /// a crash or a lost connection still loads.
  static Recording parse(String content) {
    final meta = <String, String>{};
    final samples = <RecSample>[];
    for (final raw in const LineSplitter().convert(content)) {
      final line = raw.trim();
      if (line.isEmpty || line == header) continue;
      if (line.startsWith('#')) {
        final m = RegExp(r'^#\s*([A-Za-z_]+):\s*(.*)$').firstMatch(line);
        if (m != null) meta[m.group(1)!] = m.group(2)!;
        continue;
      }
      final f = splitCsv(line);
      if (f.length < 4) continue;
      final t = double.tryParse(f[0]);
      final pid = int.tryParse(f[1], radix: 16);
      final v = double.tryParse(f[3]);
      if (t == null || pid == null || v == null) continue;
      samples.add(RecSample(t, pid, v));
    }
    samples.sort((a, b) => a.t.compareTo(b.t));
    return Recording(meta: meta, samples: samples);
  }

  static Future<Recording> load(File file) async => parse(await file.readAsString());
}

/// Writes samples to a CSV file as they arrive, flushing every second so a
/// crash or dropped connection loses at most a second of data.
class RecordingWriter {
  RecordingWriter._(this.file, this._sink, this._t0, this.startedAt);

  final File file;
  final IOSink _sink;
  final double _t0;
  final DateTime startedAt;
  final StringBuffer _pending = StringBuffer();
  Timer? _flushTimer;
  bool _closed = false;

  int samples = 0;
  int bytes = 0;

  /// Starts a recording into [file]. [t0] is the store time that becomes 0.
  static Future<RecordingWriter> create(File file, {required double t0, Map<String, String> meta = const {}}) async {
    await file.parent.create(recursive: true);
    final started = DateTime.now();
    final sink = file.openWrite();
    final w = RecordingWriter._(file, sink, t0, started);
    final head = StringBuffer()
      ..writeln(RecordingFormat.magic)
      ..writeln('# started: ${started.toIso8601String()}');
    meta.forEach((k, v) {
      final key = k.replaceAll(RegExp(r'[^A-Za-z_]'), '_');
      head.writeln('# $key: ${v.replaceAll('\n', ' ')}');
    });
    head.writeln(RecordingFormat.header);
    w._write(head.toString());
    w._flushTimer = Timer.periodic(const Duration(seconds: 1), (_) => w._flush());
    return w;
  }

  double get duration => samples == 0 ? 0 : _lastT;
  double _lastT = 0;

  void add(int pid, double storeTime, double value) {
    if (_closed) return;
    final t = math.max(0.0, storeTime - _t0);
    _lastT = t;
    _pending.writeln(RecordingFormat.line(RecSample(t, pid, value)));
    samples++;
  }

  void _write(String s) {
    _sink.write(s);
    bytes += s.length;
  }

  /// Hands the buffered lines to the file sink, which writes them out on its
  /// own. (IOSink.flush() is not used: it locks the sink, and a sample
  /// arriving meanwhile would throw.)
  void _flush() {
    if (_pending.isEmpty) return;
    _write(_pending.toString());
    _pending.clear();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _flushTimer?.cancel();
    _flush();
    await _sink.close();
  }
}

/// Plays a [Recording] into a [DataStore] in real time (or faster/slower).
/// While it runs, the store's clock follows the playback position, so charts
/// behave exactly as with live data.
class RecordingPlayer {
  RecordingPlayer(this.recording, this.store) {
    store.clockOverride = () => _position;
    store.clear();
  }

  final Recording recording;
  final DataStore store;

  double _position = 0;
  int _next = 0;
  double speed = 1;
  bool _playing = false;
  Timer? _timer;
  final Stopwatch _wall = Stopwatch();
  void Function()? onChanged;

  double get position => _position;
  bool get playing => _playing;
  bool get atEnd => _position >= recording.duration;

  void play() {
    if (_playing) return;
    if (atEnd) seek(0);
    _playing = true;
    _wall
      ..reset()
      ..start();
    _timer = Timer.periodic(const Duration(milliseconds: 30), (_) => _tick());
    onChanged?.call();
  }

  void pause() {
    _playing = false;
    _timer?.cancel();
    _timer = null;
    _wall.stop();
    onChanged?.call();
  }

  void _tick() {
    final dt = _wall.elapsedMicroseconds / 1e6;
    _wall
      ..reset()
      ..start();
    _advanceTo(math.min(recording.duration, _position + dt * speed));
    if (atEnd) pause();
    onChanged?.call();
  }

  void _advanceTo(double t) {
    final s = recording.samples;
    while (_next < s.length && s[_next].t <= t) {
      final x = s[_next];
      store.add(x.pid, x.value, x.t);
      _next++;
    }
    _position = t;
  }

  /// Jumps to [t]: the store is rebuilt with everything up to that point.
  void seek(double t) {
    t = t.clamp(0, recording.duration).toDouble();
    store.clear();
    _next = 0;
    _advanceTo(t);
    store.version++;
    onChanged?.call();
  }

  /// Stops playback and gives the store back its real clock.
  void dispose() {
    pause();
    store.clockOverride = null;
    store.clear();
  }
}
