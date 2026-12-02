import 'dart:math';

/// A software ELM327 attached to a simulated car (ISO 15765-4 CAN 11/500).
///
/// It is used for demo mode, for tests, and (via `bin/elm327_emulator.dart`)
/// as a fake Wi-Fi adapter. It follows the real ELM327 output format: echo,
/// spaces, headers, `SEARCHING...`, multi-frame (ISO-TP) replies, two ECUs
/// (engine 7E8, transmission 7E9), stored/pending/permanent DTCs, freeze frame,
/// readiness monitors, VIN and clearing codes.
class Elm327Emulator {
  Elm327Emulator({
    this.identity = 'ELM327 v1.5',
    Set<String>? rejectedCommands,
    this.ignitionOn = true,
    this.engineRunning = true,
  }) : rejectedCommands = rejectedCommands ?? <String>{} {
    _uptime.start();
    _captureFreezeFrame();
  }

  /// What `ATZ` / `ATI` reports.
  final String identity;

  /// AT commands (e.g. `{'ATAT2'}`) to answer with `?`, imitating clones.
  final Set<String> rejectedCommands;

  bool ignitionOn;
  bool engineRunning;

  /// Imitates ECUs that answer Mode 04 with 7F 04 22 while the engine runs.
  bool refuseClearWhileRunning = false;

  /// Imitates ECUs that only accept one PID per Mode 01 request.
  bool rejectMultiPid = false;

  /// Imitates clones that answer `?` to the response-count digit (`010C1`).
  bool rejectResponseHint = false;

  /// Number of OBD (non-AT) requests received; for tests.
  int obdRequests = 0;

  // ---- Adapter settings ---------------------------------------------------
  bool echo = true;
  bool linefeeds = false;
  bool spaces = true;
  bool headers = false;
  int protocol = 0;
  bool _searched = false;

  /// True right after `ATZ`/`ATWS`, so a transport can add the reset delay.
  bool lastCommandWasReset = false;

  // ---- Vehicle state ------------------------------------------------------
  final Stopwatch _uptime = Stopwatch();
  final Random _rng = Random();

  List<String> storedDtcs = ['P0301', 'P0420'];
  List<String> pendingDtcs = ['P0171'];
  List<String> permanentDtcs = ['P0420'];
  bool milOn = true;
  String vin = '1HGCM82633A004352';
  int distanceMilOnKm = 124;
  int distanceSinceClearKm = 3480;
  int warmupsSinceClear = 41;
  int minutesSinceClear = 5200;

  /// Readiness byte D of PID 01 (bit set = monitor NOT complete).
  int _incompleteMonitors = 0x04;
  static const int _readinessB = 0x07; // misfire, fuel, components supported; spark ignition
  static const int _readinessC = 0x65; // catalyst, EVAP, O2 sensor, O2 heater supported

  final Map<int, List<int>> _freezeFrame = {};

  // ---- Public entry point -------------------------------------------------

  /// Handles one command line (without CR) and returns exactly what a real
  /// adapter would send back, ending with the `>` prompt.
  String process(String input) {
    lastCommandWasReset = false;
    final cmd = input.replaceAll(' ', '').toUpperCase();
    final eol = linefeeds ? '\r\n' : '\r';
    final echoOn = echo;
    final List<String> lines;
    if (cmd.isEmpty) {
      lines = const [];
    } else if (cmd.startsWith('AT')) {
      lines = rejectedCommands.contains(cmd) ? const ['?'] : _at(cmd.substring(2));
    } else {
      lines = _obd(cmd);
    }
    final out = StringBuffer();
    if (echoOn) out.write('$input$eol');
    for (final line in lines) {
      out.write('$line$eol');
    }
    out.write('$eol>');
    return out.toString();
  }

  // ---- AT commands --------------------------------------------------------

  void _reset() {
    echo = true;
    linefeeds = false;
    spaces = true;
    headers = false;
    protocol = 0;
    _searched = false;
    lastCommandWasReset = true;
  }

  List<String> _at(String c) {
    switch (c) {
      case 'Z':
      case 'WS':
        _reset();
        return [identity];
      case 'D':
        final keepEcho = echo;
        _reset();
        lastCommandWasReset = false;
        echo = keepEcho;
        return const ['OK'];
      case 'I':
        return [identity];
      case '@1':
        return const ['OBDII to RS232 Interpreter'];
      case 'E0':
      case 'E1':
        echo = c.endsWith('1');
        return const ['OK'];
      case 'L0':
      case 'L1':
        linefeeds = c.endsWith('1');
        return const ['OK'];
      case 'S0':
      case 'S1':
        spaces = c.endsWith('1');
        return const ['OK'];
      case 'H0':
      case 'H1':
        headers = c.endsWith('1');
        return const ['OK'];
      case 'RV':
        final base = !ignitionOn ? 12.4 : (engineRunning ? 14.1 : 12.2);
        return ['${(base + _rng.nextDouble() * 0.2 - 0.1).toStringAsFixed(1)}V'];
      case 'DP':
        if (protocol == 0) {
          return [_searched ? 'AUTO, ISO 15765-4 (CAN 11/500)' : 'AUTO'];
        }
        return [_protocolName(protocol)];
      case 'DPN':
        if (protocol == 0) return [_searched ? 'A6' : 'A0'];
        return [protocol.toRadixString(16).toUpperCase()];
    }
    if (c.startsWith('SP') || c.startsWith('TP')) {
      final arg = c.substring(2);
      final n = int.tryParse(arg.isEmpty ? '' : arg.substring(arg.length - 1), radix: 16);
      if (n == null || n > 12) return const ['?'];
      protocol = n;
      _searched = false;
      return const ['OK'];
    }
    const okPrefixes = [
      'M0', 'M1', 'AT0', 'AT1', 'AT2', 'CAF0', 'CAF1', 'PC', 'R0', 'R1',
      'V0', 'V1', 'ST', 'SH', 'CRA', 'CF', 'CM', 'AR', 'AL', 'NL', 'IB',
    ];
    for (final p in okPrefixes) {
      if (c.startsWith(p)) return const ['OK'];
    }
    return const ['?'];
  }

  static String _protocolName(int p) => switch (p) {
        1 => 'SAE J1850 PWM',
        2 => 'SAE J1850 VPW',
        3 => 'ISO 9141-2',
        4 => 'ISO 14230-4 (KWP 5BAUD)',
        5 => 'ISO 14230-4 (KWP FAST)',
        6 => 'ISO 15765-4 (CAN 11/500)',
        7 => 'ISO 15765-4 (CAN 29/500)',
        8 => 'ISO 15765-4 (CAN 11/250)',
        9 => 'ISO 15765-4 (CAN 29/250)',
        10 => 'SAE J1939 (CAN 29/250)',
        _ => 'USER CAN',
      };

  // ---- OBD requests -------------------------------------------------------

  static final _hex = RegExp(r'^[0-9A-F]+$');

  List<String> _obd(String cmd) {
    if (!_hex.hasMatch(cmd) || cmd.length < 2) return const ['?'];
    obdRequests++;
    // Optional trailing "expected responses" digit, e.g. 010C1.
    if (cmd.length.isOdd) {
      if (rejectResponseHint) return const ['?'];
      cmd = cmd.substring(0, cmd.length - 1);
    }

    final prefix = <String>[];
    if (protocol == 0 && !_searched) prefix.add('SEARCHING...');

    if (!ignitionOn) {
      return protocol == 0 ? [...prefix, 'UNABLE TO CONNECT'] : const ['NO DATA'];
    }
    if (protocol != 0 && protocol != 6) {
      if (protocol >= 6) return const ['CAN ERROR'];
      if (protocol >= 3) return const ['BUS INIT: ...ERROR'];
      return const ['NO DATA'];
    }
    _searched = true;

    final bytes = <int>[
      for (var i = 0; i < cmd.length; i += 2) int.parse(cmd.substring(i, i + 2), radix: 16),
    ];
    final mode = bytes.first;
    final args = bytes.sublist(1);

    final out = <String>[];
    final engine = _engineEcu(mode, args);
    if (engine != null) out.addAll(_format('7E8', engine));
    final tcm = _transmissionEcu(mode, args);
    if (tcm != null) out.addAll(_format('7E9', tcm));
    if (out.isEmpty) return [...prefix, 'NO DATA'];
    return [...prefix, ...out];
  }

  List<int>? _engineEcu(int mode, List<int> args) {
    switch (mode) {
      case 0x01:
        return _mode01(args);
      case 0x02:
        return _mode02(args);
      case 0x03:
        return _dtcReply(0x43, storedDtcs);
      case 0x04:
        if (_refuseClear) return const [0x7F, 0x04, 0x22];
        _clearCodes();
        return const [0x44];
      case 0x07:
        return _dtcReply(0x47, pendingDtcs);
      case 0x09:
        return _mode09(args);
      case 0x0A:
        return _dtcReply(0x4A, permanentDtcs);
    }
    return null;
  }

  bool get _refuseClear => refuseClearWhileRunning && engineRunning;

  List<int>? _transmissionEcu(int mode, List<int> args) {
    switch (mode) {
      case 0x01:
        if (args.length == 1 && args.first == 0x00) return const [0x41, 0x00, 0x80, 0x00, 0x00, 0x00];
        if (args.length == 1 && args.first == 0x01) return const [0x41, 0x01, 0x00, 0x00, 0x00, 0x00];
        return null;
      case 0x03:
        return const [0x43, 0x00];
      case 0x04:
        return _refuseClear ? const [0x7F, 0x04, 0x22] : const [0x44];
      case 0x07:
        return const [0x47, 0x00];
      case 0x0A:
        return const [0x4A, 0x00];
    }
    return null;
  }

  // ---- Mode 01 ------------------------------------------------------------

  late final Set<int> _mode01Pids = {
    0x01, 0x03, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10,
    0x11, 0x1C, 0x1F, 0x21, 0x2F, 0x30, 0x31, 0x33, 0x41, 0x42, 0x46, 0x4E,
    0x51, 0x5C,
  };

  List<int>? _mode01(List<int> pids) {
    if (pids.isEmpty || pids.length > 6) return null;
    if (rejectMultiPid && pids.length > 1) return null;
    final payload = <int>[0x41];
    for (final pid in pids) {
      final value = _pidValue(pid);
      if (value != null) payload..add(pid)..addAll(value);
    }
    return payload.length > 1 ? payload : null;
  }

  List<int>? _bitmap(Set<int> supported, int base) {
    if (base != 0 && !supported.contains(base)) return null;
    var mask = 0;
    for (var i = 1; i <= 32; i++) {
      final pid = base + i;
      final isSupported = i == 32
          ? supported.any((p) => p > base + 32)
          : supported.contains(pid);
      if (isSupported) mask |= 1 << (32 - i);
    }
    return [(mask >> 24) & 0xFF, (mask >> 16) & 0xFF, (mask >> 8) & 0xFF, mask & 0xFF];
  }

  Set<int> get _mode01WithRanges {
    final all = {..._mode01Pids};
    // A range PID (0x20, 0x40...) is supported when a higher PID exists.
    for (var base = 0x20; base <= 0xE0; base += 0x20) {
      if (all.any((p) => p > base)) all.add(base);
    }
    return all;
  }

  double get _t => _uptime.elapsedMilliseconds / 1000.0;

  double get _speed {
    if (!engineRunning) return 0;
    final p = _t % 120;
    if (p < 10) return 0;
    if (p < 40) return 90 * (1 - cos((p - 10) / 30 * pi)) / 2;
    if (p < 80) return 90 + 5 * sin(p * 0.4);
    if (p < 100) return 90 * (1 + cos((p - 80) / 20 * pi)) / 2;
    return 0;
  }

  bool get _accelerating {
    final p = _t % 120;
    return p >= 10 && p < 40;
  }

  double get _rpm => engineRunning
      ? (780 + _speed * 24 + (_accelerating ? 900 : 0) + 40 * sin(_t * 3)).clamp(0, 7000)
      : 0;
  double get _coolant => 20 + 70 * (1 - exp(-_t / 90));
  double get _load => engineRunning
      ? (18 + _speed * 0.35 + (_accelerating ? 35 : 0) + 4 * sin(_t)).clamp(0, 100)
      : 0;
  double get _throttle => engineRunning ? (14 + (_accelerating ? 30 : _speed * 0.1)).clamp(0, 100).toDouble() : 0;

  static int _u8(num v) => v.round().clamp(0, 255);
  static List<int> _u16(num v) {
    final x = v.round().clamp(0, 0xFFFF);
    return [x >> 8, x & 0xFF];
  }

  List<int>? _pidValue(int pid) {
    if (pid % 0x20 == 0) return _bitmap(_mode01WithRanges, pid);
    if (!_mode01Pids.contains(pid)) return null;
    switch (pid) {
      case 0x01:
        final a = (milOn ? 0x80 : 0) | (storedDtcs.length & 0x7F);
        return [a, _readinessB, _readinessC, _incompleteMonitors];
      case 0x03:
        return [_coolant > 60 ? 0x02 : 0x01, 0x00];
      case 0x04:
        return [_u8(_load * 255 / 100)];
      case 0x05:
        return [_u8(_coolant + 40)];
      case 0x06:
        return [_u8(3 * sin(_t * 1.3) * 128 / 100 + 128)];
      case 0x07:
        return [_u8(4.7 * 128 / 100 + 128)];
      case 0x0B:
        return [_u8(30 + _load * 0.7)];
      case 0x0C:
        return _u16(_rpm * 4);
      case 0x0D:
        return [_u8(_speed)];
      case 0x0E:
        return [_u8((10 + _speed / 10 + 64) * 2)];
      case 0x0F:
        return [_u8(28 + 40)];
      case 0x10:
        // ~2.0 L engine: rpm/120 intake strokes/s x 2.4 g of air at full load.
        return _u16(_rpm / 120 * 2.4 * _load / 100 * 100);
      case 0x11:
        return [_u8(_throttle * 255 / 100)];
      case 0x1C:
        return const [0x06];
      case 0x1F:
        return _u16(_t);
      case 0x21:
        return _u16(distanceMilOnKm);
      case 0x2F:
        return [_u8(63 * 255 / 100)];
      case 0x30:
        return [_u8(warmupsSinceClear)];
      case 0x31:
        return _u16(distanceSinceClearKm);
      case 0x33:
        return const [101];
      case 0x41:
        return [0x00, _readinessB, _readinessC, _incompleteMonitors | 0x21];
      case 0x42:
        return _u16((engineRunning ? 14.1 : 12.3) * 1000);
      case 0x46:
        return [_u8(22 + 40)];
      case 0x4E:
        return _u16(minutesSinceClear);
      case 0x51:
        return const [0x01];
      case 0x5C:
        return [_u8(max(_coolant - 5, 20) + 40)];
    }
    return null;
  }

  // ---- Mode 02 (freeze frame) ---------------------------------------------

  void _captureFreezeFrame() {
    _freezeFrame
      ..clear()
      ..[0x02] = _encodeDtc(storedDtcs.first)
      ..[0x04] = [_u8(62 * 255 / 100)]
      ..[0x05] = [_u8(88 + 40)]
      ..[0x0C] = _u16(2450 * 4)
      ..[0x0D] = [_u8(72)]
      ..[0x11] = [_u8(31 * 255 / 100)];
  }

  List<int>? _mode02(List<int> args) {
    if (args.length != 2 || args[1] != 0 || _freezeFrame.isEmpty) return null;
    final pid = args[0];
    if (pid == 0x00) {
      return [0x42, 0x00, 0x00, ..._bitmap(_freezeFrame.keys.toSet(), 0)!];
    }
    final value = _freezeFrame[pid];
    return value == null ? null : [0x42, pid, 0x00, ...value];
  }

  // ---- Mode 03/07/0A and 04 -----------------------------------------------

  static List<int> _encodeDtc(String code) {
    const letters = 'PCBU';
    final letter = letters.indexOf(code[0].toUpperCase());
    final first = int.parse(code[1]);
    final rest = int.parse(code.substring(2), radix: 16);
    return [(letter << 6) | (first << 4) | (rest >> 8), rest & 0xFF];
  }

  List<int> _dtcReply(int sid, List<String> codes) =>
      [sid, codes.length, for (final c in codes) ..._encodeDtc(c)];

  void _clearCodes() {
    storedDtcs = [];
    pendingDtcs = [];
    milOn = false;
    _freezeFrame.clear();
    distanceMilOnKm = 0;
    distanceSinceClearKm = 0;
    warmupsSinceClear = 0;
    minutesSinceClear = 0;
    _incompleteMonitors = _readinessC; // every supported monitor resets
  }

  // ---- Mode 09 ------------------------------------------------------------

  static List<int> _ascii(String s, int length) =>
      [for (var i = 0; i < length; i++) i < s.length ? s.codeUnitAt(i) : 0x00];

  List<int>? _mode09(List<int> args) {
    if (args.length != 1) return null;
    switch (args.first) {
      case 0x00:
        return const [0x49, 0x00, 0x54, 0x40, 0x00, 0x00];
      case 0x02:
        return [0x49, 0x02, 0x01, ..._ascii(vin, 17)];
      case 0x04:
        return [0x49, 0x04, 0x01, ..._ascii('EMU-CAL-0001', 16)];
      case 0x06:
        return const [0x49, 0x06, 0x01, 0x12, 0x34, 0xAB, 0xCD];
      case 0x0A:
        return [0x49, 0x0A, 0x01, ..._ascii('ECM\u0000-EngineControl', 20)];
    }
    return null;
  }

  // ---- Output formatting --------------------------------------------------

  String _hx(int b) => b.toRadixString(16).padLeft(2, '0').toUpperCase();
  String _join(Iterable<String> parts) => parts.join(spaces ? ' ' : '');

  /// Formats one ECU reply as the ELM327 prints it (single or multi-frame).
  List<String> _format(String header, List<int> payload) {
    if (payload.length <= 7) {
      if (!headers) return [_join(payload.map(_hx))];
      return [_join([header, _hx(payload.length), ...payload.map(_hx)])];
    }

    final total = payload.length;
    final frames = <List<int>>[
      [0x10 | (total >> 8), total & 0xFF, ...payload.sublist(0, 6)],
    ];
    var index = 6;
    var seq = 1;
    while (index < total) {
      final chunk = payload.sublist(index, min(index + 7, total));
      frames.add([0x20 | (seq & 0x0F), ...chunk, ...List.filled(7 - chunk.length, 0x00)]);
      index += 7;
      seq++;
    }

    if (headers) {
      return [for (final f in frames) _join([header, ...f.map(_hx)])];
    }
    // Headers off: total length line, then "n:" numbered data lines.
    return [
      total.toRadixString(16).padLeft(3, '0').toUpperCase(),
      for (var i = 0; i < frames.length; i++)
        '${(i & 0x0F).toRadixString(16).toUpperCase()}:${spaces ? ' ' : ''}'
            '${_join((i == 0 ? frames[i].sublist(2) : frames[i].sublist(1)).map(_hx))}',
    ];
  }
}
