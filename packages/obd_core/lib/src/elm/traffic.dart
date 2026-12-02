enum TrafficKind { tx, rx, info, error }

/// One entry of the adapter traffic log (shown in the terminal page).
class TrafficEntry {
  TrafficEntry(this.kind, this.text, [DateTime? time])
      : time = time ?? DateTime.now();

  final DateTime time;
  final TrafficKind kind;
  final String text;

  @override
  String toString() {
    final prefix = switch (kind) {
      TrafficKind.tx => '>>',
      TrafficKind.rx => '<<',
      TrafficKind.info => '--',
      TrafficKind.error => '!!',
    };
    return '${time.toIso8601String()} $prefix $text';
  }
}
