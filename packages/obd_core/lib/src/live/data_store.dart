import 'dart:typed_data';

/// Fixed-capacity ring buffer of (time, value) samples for one PID.
class PidSeries {
  PidSeries(this.pid, {int capacity = 36000})
      : _t = Float64List(capacity),
        _v = Float64List(capacity);

  final int pid;
  final Float64List _t;
  final Float64List _v;
  int _start = 0;
  int _length = 0;

  /// Samples ever added, including ones overwritten by the ring buffer.
  int totalSamples = 0;

  int get capacity => _t.length;
  int get length => _length;
  bool get isEmpty => _length == 0;

  int _index(int i) => (_start + i) % _t.length;

  /// Time (seconds since the store started) of sample [i]; 0 is the oldest.
  double timeAt(int i) => _t[_index(i)];
  double valueAt(int i) => _v[_index(i)];

  double? get latestValue => _length == 0 ? null : valueAt(_length - 1);
  double? get latestTime => _length == 0 ? null : timeAt(_length - 1);

  void add(double t, double v) {
    final cap = _t.length;
    if (_length < cap) {
      final i = _index(_length);
      _t[i] = t;
      _v[i] = v;
      _length++;
    } else {
      _t[_start] = t;
      _v[_start] = v;
      _start = (_start + 1) % cap;
    }
    totalSamples++;
  }

  void clear() {
    _start = 0;
    _length = 0;
  }

  /// Index of the first sample with time >= [t] (binary search).
  int lowerBound(double t) {
    var lo = 0;
    var hi = _length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (timeAt(mid) < t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// Min, max and mean of samples with time >= [from], or null if none.
  SeriesStats? statsSince(double from) {
    final start = lowerBound(from);
    if (start >= _length) return null;
    var min = double.infinity;
    var max = double.negativeInfinity;
    var sum = 0.0;
    for (var i = start; i < _length; i++) {
      final v = valueAt(i);
      if (v < min) min = v;
      if (v > max) max = v;
      sum += v;
    }
    return SeriesStats(min, max, sum / (_length - start), _length - start);
  }

  /// Samples per second over the last [window] seconds before [now].
  double rateHz(double now, {double window = 3}) {
    final n = _length - lowerBound(now - window);
    return n / window;
  }
}

class SeriesStats {
  const SeriesStats(this.min, this.max, this.mean, this.count);
  final double min;
  final double max;
  final double mean;
  final int count;
}

/// All recorded live data, keyed by PID. Times are seconds since creation
/// (monotonic clock), so a dropped wall-clock adjustment can't break charts.
class DataStore {
  DataStore({this.capacityPerPid = 36000}) {
    _clock.start();
  }

  /// 36000 = 30 minutes at 20 Hz.
  final int capacityPerPid;
  final Stopwatch _clock = Stopwatch();
  final Map<int, PidSeries> _series = {};
  final DateTime startedAt = DateTime.now();

  /// Increases on every change; cheap change detection for UI repaint.
  int version = 0;

  /// Replaces the clock while a recording is replayed.
  double Function()? clockOverride;

  /// Called for every added sample (e.g. by the recorder).
  final List<void Function(int pid, double t, double value)> listeners = [];

  double get now => clockOverride?.call() ?? _clock.elapsedMicroseconds / 1e6;

  /// True while time comes from a replayed recording.
  bool get replaying => clockOverride != null;

  Iterable<int> get pids => _series.keys;

  PidSeries? operator [](int pid) => _series[pid];

  PidSeries seriesFor(int pid) =>
      _series.putIfAbsent(pid, () => PidSeries(pid, capacity: capacityPerPid));

  void add(int pid, double value, [double? t]) {
    final time = t ?? now;
    seriesFor(pid).add(time, value);
    version++;
    for (final l in listeners) {
      l(pid, time, value);
    }
  }

  void clear() {
    for (final s in _series.values) {
      s.clear();
    }
    version++;
  }
}
