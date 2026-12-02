/// Readiness monitor status from PID 01 (since codes cleared) or PID 41
/// (this drive cycle).
enum MonitorState { complete, incomplete, notSupported }

class MonitorStatus {
  const MonitorStatus(this.name, this.state, {this.continuous = false});
  final String name;
  final MonitorState state;

  /// Misfire, fuel system and components run continuously while driving.
  final bool continuous;

  bool get supported => state != MonitorState.notSupported;
}

class ReadinessStatus {
  ReadinessStatus({required this.compressionIgnition, required this.monitors});

  final bool compressionIgnition;
  final List<MonitorStatus> monitors;

  Iterable<MonitorStatus> get supported => monitors.where((m) => m.supported);
  int get incompleteCount => supported.where((m) => m.state == MonitorState.incomplete).length;
  bool get allComplete => incompleteCount == 0;

  static const _spark = [
    'Catalyst',
    'Heated catalyst',
    'Evaporative system',
    'Secondary air system',
    'A/C refrigerant',
    'Oxygen sensor',
    'Oxygen sensor heater',
    'EGR and/or VVT system',
  ];

  static const _compression = [
    'NMHC catalyst',
    'NOx/SCR aftertreatment',
    null,
    'Boost pressure',
    null,
    'Exhaust gas sensor',
    'Particulate filter',
    'EGR and/or VVT system',
  ];

  /// Decodes bytes B, C, D of PID 01 or PID 41 (byte A excluded).
  ///
  /// B: bit 3 = compression ignition; bits 0-2 continuous monitors
  ///    supported/enabled, bits 4-6 the same monitors incomplete.
  /// C: non-continuous monitors supported/enabled. D: same, incomplete.
  static ReadinessStatus decode(int b, int c, int d) {
    final compression = b & 0x08 != 0;
    MonitorState state(bool supported, bool incomplete) => !supported
        ? MonitorState.notSupported
        : (incomplete ? MonitorState.incomplete : MonitorState.complete);

    final monitors = <MonitorStatus>[
      for (final (i, name) in const [(0, 'Misfire'), (1, 'Fuel system'), (2, 'Components')])
        MonitorStatus(
          name,
          state(b & (1 << i) != 0, b & (1 << (i + 4)) != 0),
          continuous: true,
        ),
    ];
    final names = compression ? _compression : _spark;
    for (var i = 0; i < 8; i++) {
      final name = names[i];
      if (name == null) continue;
      monitors.add(MonitorStatus(name, state(c & (1 << i) != 0, d & (1 << i) != 0)));
    }
    return ReadinessStatus(compressionIgnition: compression, monitors: monitors);
  }
}
