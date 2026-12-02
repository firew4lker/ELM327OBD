import '../elm/protocols.dart';

/// The reply of one ECU to one OBD request, with transport framing removed.
class EcuResponse {
  EcuResponse({required this.ecu, required this.data, required this.isCan, List<List<int>>? frames})
      : frames = frames ?? [data];

  /// ECU address as shown by the adapter: "7E8" (CAN 11-bit), "18DAF110"
  /// (CAN 29-bit), "10" (legacy source address) or "ECU1".. when headers are off.
  final String ecu;

  /// Complete payload starting with the response service id (e.g. 0x41).
  /// For CAN this is the reassembled ISO-TP message; for legacy protocols the
  /// concatenation of all frames.
  final List<int> data;

  /// Legacy protocols send multi-part replies as separate frames, each
  /// starting with the service id; decoders that care use these.
  final List<List<int>> frames;

  final bool isCan;

  int? get serviceId => data.isEmpty ? null : data.first;

  /// True for a negative response (0x7F service NRC).
  bool get isNegative => serviceId == 0x7F;

  @override
  String toString() => '$ecu: ${data.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}';
}

/// How the adapter formats replies, needed to split header from data.
enum HeaderFormat { can11, can29, legacy, none }

/// Turns ELM327 reply lines into per-ECU messages.
class ObdResponseParser {
  ObdResponseParser({required this.protocol, required this.headersOn});

  final ObdProtocol? protocol;
  final bool headersOn;

  bool get _isCan => protocol == null || protocol!.isCan;

  static final _hexOnly = RegExp(r'^[0-9A-F]+$');

  HeaderFormat _formatFor(String line) {
    if (!headersOn) return HeaderFormat.none;
    switch (protocol?.number) {
      case 6 || 8 || 11 || 12:
        return HeaderFormat.can11;
      case 7 || 9 || 10:
        return HeaderFormat.can29;
      case 1 || 2 || 3 || 4 || 5:
        return HeaderFormat.legacy;
    }
    // Protocol unknown: guess from the line shape.
    if (line.length.isOdd) return HeaderFormat.can11;
    if (line.startsWith('18DA')) return HeaderFormat.can29;
    return HeaderFormat.legacy;
  }

  static List<int> _bytes(String hex) => [
        for (var i = 0; i + 1 < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
      ];

  /// Parses data lines (errors and status lines already removed). Negative
  /// responses (0x7F) are dropped; see [parseAll].
  List<EcuResponse> parse(List<String> lines) =>
      parseAll(lines).where((r) => !r.isNegative).toList();

  /// Like [parse] but keeps negative responses.
  List<EcuResponse> parseAll(List<String> lines) {
    final cleaned = [
      for (final l in lines) l.replaceAll(' ', '').toUpperCase(),
    ].where((l) => l.isNotEmpty).toList();

    final result = headersOn ? _parseWithHeaders(cleaned) : _parseWithoutHeaders(cleaned);
    return result.where((r) => r.data.isNotEmpty).toList();
  }

  List<EcuResponse> _parseWithHeaders(List<String> lines) {
    // Keep ECUs in the order they first answered.
    final order = <String>[];
    final canFrames = <String, List<List<int>>>{};
    final legacyFrames = <String, List<List<int>>>{};

    for (final line in lines) {
      if (!_hexOnly.hasMatch(line)) continue;
      final format = _formatFor(line);
      switch (format) {
        case HeaderFormat.can11:
        case HeaderFormat.can29:
          final headerLen = format == HeaderFormat.can11 ? 3 : 8;
          if (line.length < headerLen + 2) continue;
          final ecu = line.substring(0, headerLen);
          if (!order.contains(ecu)) order.add(ecu);
          canFrames.putIfAbsent(ecu, () => []).add(_bytes(line.substring(headerLen)));
        case HeaderFormat.legacy:
          // 3 header bytes (priority, target, source), data, checksum.
          final bytes = _bytes(line);
          if (bytes.length < 5) continue;
          final ecu = bytes[2].toRadixString(16).padLeft(2, '0').toUpperCase();
          if (!order.contains(ecu)) order.add(ecu);
          legacyFrames.putIfAbsent(ecu, () => []).add(bytes.sublist(3, bytes.length - 1));
        case HeaderFormat.none:
          break;
      }
    }

    final out = <EcuResponse>[];
    for (final ecu in order) {
      final can = canFrames[ecu];
      if (can != null) {
        out.addAll(_assembleIsoTp(ecu, can));
      }
      final legacy = legacyFrames[ecu];
      if (legacy != null) {
        out.add(EcuResponse(
          ecu: ecu,
          data: [for (final f in legacy) ...f],
          frames: legacy,
          isCan: false,
        ));
      }
    }
    return out;
  }

  /// Reassembles ISO 15765-2 frames (PCI byte first) from one ECU.
  List<EcuResponse> _assembleIsoTp(String ecu, List<List<int>> frames) {
    final out = <EcuResponse>[];
    List<int>? buffer;
    var expected = 0;

    for (final f in frames) {
      if (f.isEmpty) continue;
      final type = f[0] >> 4;
      switch (type) {
        case 0: // single frame
          final len = f[0] & 0x0F;
          if (len == 0 || f.length < 1 + len) continue;
          out.add(EcuResponse(ecu: ecu, data: f.sublist(1, 1 + len), isCan: true));
        case 1: // first frame
          if (f.length < 2) continue;
          expected = ((f[0] & 0x0F) << 8) | f[1];
          buffer = [...f.sublist(2)];
        case 2: // consecutive frame
          if (buffer == null) continue;
          buffer.addAll(f.sublist(1));
          if (buffer.length >= expected) {
            out.add(EcuResponse(ecu: ecu, data: buffer.sublist(0, expected), isCan: true));
            buffer = null;
          }
        default: // flow control and unknown frames are ignored
          break;
      }
    }
    if (buffer != null && buffer.isNotEmpty) {
      // Incomplete message: return what arrived rather than nothing.
      out.add(EcuResponse(ecu: ecu, data: buffer, isCan: true));
    }
    return out;
  }

  static final _lengthLine = RegExp(r'^[0-9A-F]{3}$');
  static final _indexedLine = RegExp(r'^([0-9A-F]):([0-9A-F]*)$');

  List<EcuResponse> _parseWithoutHeaders(List<String> lines) {
    final out = <EcuResponse>[];
    var n = 0;
    String nextName() => 'ECU${++n}';

    if (!_isCan) {
      final frames = [
        for (final l in lines)
          if (_hexOnly.hasMatch(l)) _bytes(l),
      ];
      if (frames.isNotEmpty) {
        out.add(EcuResponse(ecu: nextName(), data: [for (final f in frames) ...f], frames: frames, isCan: false));
      }
      return out;
    }

    List<int>? buffer;
    var expected = 0;
    void flush() {
      if (buffer != null && buffer!.isNotEmpty) {
        out.add(EcuResponse(
          ecu: nextName(),
          data: buffer!.length > expected ? buffer!.sublist(0, expected) : buffer!,
          isCan: true,
        ));
      }
      buffer = null;
    }

    for (final line in lines) {
      if (_lengthLine.hasMatch(line)) {
        flush();
        expected = int.parse(line, radix: 16);
        buffer = [];
        continue;
      }
      final m = _indexedLine.firstMatch(line);
      if (m != null && buffer != null) {
        buffer!.addAll(_bytes(m.group(2)!));
        if (buffer!.length >= expected) flush();
        continue;
      }
      if (_hexOnly.hasMatch(line)) {
        flush();
        out.add(EcuResponse(ecu: nextName(), data: _bytes(line), isCan: true));
      }
    }
    flush();
    return out;
  }
}

/// Human-friendly name for an ECU address.
String ecuDisplayName(String ecu) {
  switch (ecu) {
    case '7E8':
      return 'Engine (7E8)';
    case '7E9':
      return 'Transmission (7E9)';
    case '7EA':
    case '7EB':
    case '7EC':
    case '7ED':
    case '7EE':
    case '7EF':
      return 'ECU ${int.parse(ecu, radix: 16) - 0x7E7} ($ecu)';
  }
  if (ecu.length == 8 && ecu.startsWith('18DAF1')) {
    final src = ecu.substring(6);
    return switch (src) {
      '10' => 'Engine ($ecu)',
      '18' => 'Transmission ($ecu)',
      _ => 'ECU $src ($ecu)',
    };
  }
  if (ecu.length == 2) {
    return switch (ecu) {
      '10' => 'Engine ($ecu)',
      '18' => 'Transmission ($ecu)',
      _ => 'ECU $ecu',
    };
  }
  return ecu;
}
