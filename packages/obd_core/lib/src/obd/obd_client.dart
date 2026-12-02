import '../elm/adapter_info.dart';
import '../elm/elm327.dart';
import '../elm/elm_errors.dart';
import '../elm/protocols.dart';
import 'dtc.dart';
import 'obd_message.dart';
import 'pids.dart';
import 'readiness.dart';
import 'vin.dart';

/// MIL / DTC count / readiness reported by one ECU (PID 01).
class EcuMilStatus {
  EcuMilStatus({required this.ecu, required this.milOn, required this.dtcCount, required this.readiness});
  final String ecu;
  final bool milOn;
  final int dtcCount;
  final ReadinessStatus readiness;
}

class VehicleStatus {
  VehicleStatus({
    required this.ecus,
    this.readinessThisCycle,
    this.values = const {},
    this.voltage,
    DateTime? readAt,
  }) : readAt = readAt ?? DateTime.now();

  final List<EcuMilStatus> ecus;

  /// PID 41, from the first ECU that supports it.
  final ReadinessStatus? readinessThisCycle;

  /// Other status PIDs (0x1C, 0x21, 0x30, 0x31, 0x4D, 0x4E, 0x51...) from the
  /// first ECU that answered each.
  final Map<int, List<int>> values;
  final double? voltage;
  final DateTime readAt;

  bool get milOn => ecus.any((e) => e.milOn);
  int get storedDtcCount => ecus.fold(0, (sum, e) => sum + e.dtcCount);

  /// Readiness since codes were cleared, from the ECU with the most monitors
  /// (normally the engine).
  ReadinessStatus? get readinessSinceClear {
    if (ecus.isEmpty) return null;
    final sorted = [...ecus]..sort((a, b) => b.readiness.supported.length.compareTo(a.readiness.supported.length));
    return sorted.first.readiness;
  }

  String? formatted(int pid) {
    final v = values[pid];
    final def = mode01ById[pid];
    if (v == null || def == null) return null;
    return def.format(v);
  }
}

class DtcReport {
  DtcReport({
    required this.stored,
    required this.pending,
    required this.permanent,
    this.errors = const {},
    DateTime? readAt,
  }) : readAt = readAt ?? DateTime.now();

  final List<Dtc> stored;
  final List<Dtc> pending;
  final List<Dtc> permanent;

  /// Per kind, why reading failed (e.g. Mode 0A unsupported on older cars).
  final Map<DtcKind, String> errors;
  final DateTime readAt;

  List<Dtc> of(DtcKind kind) => switch (kind) {
        DtcKind.stored => stored,
        DtcKind.pending => pending,
        DtcKind.permanent => permanent,
      };

  int get total => stored.length + pending.length + permanent.length;
}

class FreezeFrameValue {
  FreezeFrameValue(this.def, this.text, [this.bytes = const []]);
  final PidDef def;

  /// Formatted in metric units.
  final String text;

  /// Raw data bytes, for re-formatting (e.g. in other units).
  final List<int> bytes;
}

class FreezeFrame {
  FreezeFrame({required this.ecu, required this.dtc, required this.values});
  final String ecu;

  /// The DTC that caused the freeze frame to be stored.
  final String? dtc;
  final List<FreezeFrameValue> values;
}

class VehicleInfo {
  VehicleInfo({
    this.vin,
    this.calibrationIds = const {},
    this.cvns = const {},
    this.ecuNames = const {},
    this.supportedPids = const {},
    this.obdStandard,
    this.fuelType,
  });

  final String? vin;
  final Map<String, List<String>> calibrationIds;
  final Map<String, List<String>> cvns;
  final Map<String, String> ecuNames;
  final Map<String, Set<int>> supportedPids;
  final String? obdStandard;
  final String? fuelType;

  VinInfo? get vinInfo => vin == null ? null : VinInfo.decode(vin!);
}

/// Thrown when an ECU answers with a negative response.
class ObdNegativeResponse implements Exception {
  ObdNegativeResponse(this.service, this.code, this.ecu);
  final int service;
  final int code;
  final String ecu;

  String get meaning => switch (code) {
        0x11 => 'service not supported',
        0x12 => 'sub-function not supported',
        0x13 => 'incorrect message length',
        0x21 => 'busy, repeat request',
        0x22 => 'conditions not correct (engine running?)',
        0x31 => 'request out of range',
        0x33 => 'security access denied',
        0x78 => 'response pending',
        _ => 'code 0x${code.toRadixString(16)}',
      };

  @override
  String toString() => '${ecuDisplayName(ecu)} refused: $meaning';
}

/// OBD-II services on top of the ELM327 driver.
class ObdClient {
  ObdClient(this.elm, AdapterInfo info)
      : _headersOn = !info.unsupportedCommands.contains('ATH1'),
        _protocol = info.protocol == ObdProtocol.auto ? null : info.protocol;

  final Elm327 elm;
  final bool _headersOn;
  ObdProtocol? _protocol;
  Map<String, Set<int>>? _supported;

  ObdProtocol? get protocol => _protocol;

  ObdResponseParser get _parser => ObdResponseParser(protocol: _protocol, headersOn: _headersOn);

  /// Sends one OBD request and returns the positive replies per ECU.
  /// `NO DATA` gives an empty list; other adapter errors throw.
  Future<List<EcuResponse>> query(String command, {Duration timeout = const Duration(seconds: 5)}) async {
    final lines = await _send(command, timeout);
    return _parser.parse(lines);
  }

  Future<List<String>> _send(String command, Duration timeout) async {
    await _ensureProtocol();
    final r = await elm.send(command, timeout: timeout);
    if (r.error == ElmError.noData) return const [];
    if (r.error != null && r.dataLines.isEmpty) r.throwIfError();
    return r.dataLines;
  }

  /// If init could not identify the protocol (ignition was off), ask again.
  Future<void> _ensureProtocol() async {
    if (_protocol != null) return;
    final dpn = await elm.send('ATDPN');
    if (dpn.ok && dpn.lines.isNotEmpty) {
      final (p, _) = ObdProtocol.parseDpn(dpn.lines.first);
      if (p != null && p != ObdProtocol.auto) _protocol = p;
    }
  }

  // ---- Supported PIDs -----------------------------------------------------

  /// Mode 01 PIDs each ECU supports (cached for the connection).
  Future<Map<String, Set<int>>> supportedPids({bool refresh = false}) async {
    if (_supported != null && !refresh) return _supported!;
    final result = <String, Set<int>>{};
    for (var base = 0x00; base <= 0xE0; base += 0x20) {
      final responses = await query('01${_hex(base)}');
      var more = false;
      for (final r in responses) {
        if (r.data.length < 6 || r.data[0] != 0x41 || r.data[1] != base) continue;
        final set = decodeSupportedBitmap(base, r.data.sublist(2, 6));
        result.putIfAbsent(r.ecu, () => <int>{}).addAll(set);
        if (set.contains(base + 0x20)) more = true;
      }
      if (!more) break;
    }
    return _supported = result;
  }

  Set<int> _anySupported(Map<String, Set<int>> s) => {for (final v in s.values) ...v};

  /// Reads several Mode 01 PIDs; returns ECU -> PID -> data bytes.
  Future<Map<String, Map<int, List<int>>>> readPids(List<int> pids) async {
    final out = <String, Map<int, List<int>>>{};
    void merge(List<EcuResponse> responses) {
      for (final r in responses) {
        if (r.serviceId != 0x41) continue;
        out.putIfAbsent(r.ecu, () => {}).addAll(splitPidPayload(r.data));
      }
    }

    if (_protocol?.isCan ?? false) {
      // CAN allows up to 6 PIDs per request.
      for (var i = 0; i < pids.length; i += 6) {
        final chunk = pids.sublist(i, i + 6 > pids.length ? pids.length : i + 6);
        final responses = await query('01${chunk.map(_hex).join()}');
        if (responses.isEmpty && chunk.length > 1) {
          for (final pid in chunk) {
            merge(await query('01${_hex(pid)}'));
          }
        } else {
          merge(responses);
        }
      }
    } else {
      for (final pid in pids) {
        merge(await query('01${_hex(pid)}'));
      }
    }
    return out;
  }

  // ---- Status and readiness -----------------------------------------------

  static const statusPids = [0x03, 0x1C, 0x21, 0x30, 0x31, 0x41, 0x4D, 0x4E, 0x51];

  Future<VehicleStatus> readStatus() async {
    final supported = await supportedPids();
    final ecus = <EcuMilStatus>[];
    for (final r in await query('0101')) {
      if (r.data.length < 6 || r.data[0] != 0x41 || r.data[1] != 0x01) continue;
      final a = r.data[2];
      ecus.add(EcuMilStatus(
        ecu: r.ecu,
        milOn: a & 0x80 != 0,
        dtcCount: a & 0x7F,
        readiness: ReadinessStatus.decode(r.data[3], r.data[4], r.data[5]),
      ));
    }

    final any = _anySupported(supported);
    final wanted = statusPids.where(any.contains).toList();
    final values = <int, List<int>>{};
    if (wanted.isNotEmpty) {
      final perEcu = await readPids(wanted);
      for (final ecuValues in perEcu.values) {
        for (final e in ecuValues.entries) {
          values.putIfAbsent(e.key, () => e.value);
        }
      }
    }

    ReadinessStatus? thisCycle;
    final p41 = values[0x41];
    if (p41 != null && p41.length == 4) {
      thisCycle = ReadinessStatus.decode(p41[1], p41[2], p41[3]);
    }

    double? voltage;
    try {
      voltage = await elm.readVoltage();
    } catch (_) {}

    return VehicleStatus(ecus: ecus, readinessThisCycle: thisCycle, values: values, voltage: voltage);
  }

  // ---- Trouble codes ------------------------------------------------------

  Future<DtcReport> readDtcs() async {
    final lists = <DtcKind, List<Dtc>>{};
    final errors = <DtcKind, String>{};
    for (final (kind, cmd) in const [
      (DtcKind.stored, '03'),
      (DtcKind.pending, '07'),
      (DtcKind.permanent, '0A'),
    ]) {
      try {
        lists[kind] = parseDtcResponses(await query(cmd, timeout: const Duration(seconds: 8)), kind);
      } catch (e) {
        lists[kind] = const [];
        errors[kind] = e.toString();
      }
    }
    return DtcReport(
      stored: lists[DtcKind.stored]!,
      pending: lists[DtcKind.pending]!,
      permanent: lists[DtcKind.permanent]!,
      errors: errors,
    );
  }

  /// Mode 04. Returns the ECUs that confirmed. Throws when every ECU refused.
  Future<List<String>> clearDtcs() async {
    final lines = await _send('04', const Duration(seconds: 10));
    final all = ObdResponseParser(protocol: _protocol, headersOn: _headersOn);
    final confirmed = <String>[];
    ObdNegativeResponse? refusal;
    // Parse including negative replies, which parse() normally drops.
    for (final r in all.parseAll(lines)) {
      if (r.serviceId == 0x44) confirmed.add(r.ecu);
      if (r.isNegative && r.data.length >= 3 && r.data[1] == 0x04) {
        refusal ??= ObdNegativeResponse(0x04, r.data[2], r.ecu);
      }
    }
    if (confirmed.isEmpty) {
      throw refusal ?? ElmException('No ECU confirmed clearing the codes');
    }
    _supported = null;
    return confirmed;
  }

  // ---- Freeze frame (Mode 02) ---------------------------------------------

  Future<List<FreezeFrame>> readFreezeFrames() async {
    final frames = <FreezeFrame>[];
    final dtcByEcu = <String, String?>{};
    for (final r in await query('020200')) {
      final values = splitPidPayload(r.data);
      final b = values[0x02];
      if (b == null) continue;
      dtcByEcu[r.ecu] = (b[0] == 0 && b[1] == 0) ? null : decodeDtc(b[0], b[1]);
    }
    if (dtcByEcu.values.every((d) => d == null)) return frames;

    final supportedByEcu = <String, Set<int>>{};
    for (final r in await query('020000')) {
      if (r.data.length >= 7 && r.data[0] == 0x42 && r.data[1] == 0x00) {
        supportedByEcu[r.ecu] = decodeSupportedBitmap(0, r.data.sublist(3, 7));
      }
    }

    for (final entry in dtcByEcu.entries) {
      if (entry.value == null) continue;
      final ecu = entry.key;
      final supported = supportedByEcu[ecu] ?? mode01ById.keys.toSet();
      final values = <FreezeFrameValue>[];
      for (final def in mode01Pids) {
        if (!supported.contains(def.pid)) continue;
        for (final r in await query('02${_hex(def.pid)}00')) {
          if (r.ecu != ecu) continue;
          final data = splitPidPayload(r.data)[def.pid];
          if (data != null) values.add(FreezeFrameValue(def, def.format(data), data));
        }
      }
      frames.add(FreezeFrame(ecu: ecu, dtc: entry.value, values: values));
    }
    return frames;
  }

  // ---- Vehicle information (Mode 09) --------------------------------------

  Future<VehicleInfo> readVehicleInfo() async {
    final supported = await supportedPids();

    final mode09 = <String, Set<int>>{};
    for (final r in await query('0900')) {
      // CAN: [49 00 b b b b]; legacy adds a message count: [49 00 01 b b b b].
      final offset = r.isCan ? 2 : 3;
      if (r.data.length >= offset + 4 && r.data[0] == 0x49 && r.data[1] == 0x00) {
        mode09[r.ecu] = decodeSupportedBitmap(0, r.data.sublist(offset, offset + 4));
      }
    }
    bool has(int pid) => mode09.isEmpty || mode09.values.any((s) => s.contains(pid));

    String? vin;
    if (has(0x02)) {
      for (final r in await query('0902', timeout: const Duration(seconds: 8))) {
        vin ??= _decodeVin(r);
      }
    }

    final calIds = <String, List<String>>{};
    if (has(0x04)) {
      for (final r in await query('0904', timeout: const Duration(seconds: 8))) {
        final strings = _chunkStrings(_infoBytes(r, 0x04), 16);
        if (strings.isNotEmpty) calIds[r.ecu] = strings;
      }
    }

    final cvns = <String, List<String>>{};
    if (has(0x06)) {
      for (final r in await query('0906', timeout: const Duration(seconds: 8))) {
        final bytes = _infoBytes(r, 0x06);
        final list = [
          for (var i = 0; i + 4 <= bytes.length; i += 4)
            bytes.sublist(i, i + 4).map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(),
        ];
        if (list.isNotEmpty) cvns[r.ecu] = list;
      }
    }

    final names = <String, String>{};
    if (has(0x0A)) {
      for (final r in await query('090A', timeout: const Duration(seconds: 8))) {
        final strings = _chunkStrings(_infoBytes(r, 0x0A), 20);
        if (strings.isNotEmpty) names[r.ecu] = strings.first;
      }
    }

    final any = _anySupported(supported);
    final extra = [0x1C, 0x51].where(any.contains).toList();
    final values = <int, List<int>>{};
    if (extra.isNotEmpty) {
      for (final v in (await readPids(extra)).values) {
        for (final e in v.entries) {
          values.putIfAbsent(e.key, () => e.value);
        }
      }
    }

    return VehicleInfo(
      vin: vin,
      calibrationIds: calIds,
      cvns: cvns,
      ecuNames: names,
      supportedPids: supported,
      obdStandard: values[0x1C] == null ? null : mode01ById[0x1C]!.format(values[0x1C]!),
      fuelType: values[0x51] == null ? null : mode01ById[0x51]!.format(values[0x51]!),
    );
  }

  /// Payload of a Mode 09 info reply without service id, PID and item count.
  static List<int> _infoBytes(EcuResponse r, int pid) {
    if (r.isCan) {
      if (r.data.length < 3 || r.data[0] != 0x49 || r.data[1] != pid) return const [];
      return r.data.sublist(3);
    }
    // Legacy: frames [49 pid seq b1 b2 b3 b4]
    return [
      for (final f in r.frames)
        if (f.length > 3 && f[0] == 0x49 && f[1] == pid) ...f.sublist(3),
    ];
  }

  static String? _decodeVin(EcuResponse r) {
    final text = String.fromCharCodes(_infoBytes(r, 0x02).where((b) => b >= 0x30 && b < 0x7F));
    if (text.isEmpty) return null;
    return text.length > 17 ? text.substring(text.length - 17) : text;
  }

  static List<String> _chunkStrings(List<int> bytes, int size) => [
        for (var i = 0; i + size <= bytes.length || (i < bytes.length && i == 0); i += size)
          String.fromCharCodes(
            bytes.sublist(i, i + size > bytes.length ? bytes.length : i + size).map((b) => b >= 0x20 && b < 0x7F ? b : 0x20),
          ).replaceAll(RegExp(r'\s+'), ' ').trim(),
      ].where((s) => s.isNotEmpty).toList();

  static String _hex(int b) => b.toRadixString(16).padLeft(2, '0').toUpperCase();
}
