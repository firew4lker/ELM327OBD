import 'protocols.dart';

/// What we learned about the adapter and the vehicle link during init.
class AdapterInfo {
  AdapterInfo({
    required this.identity,
    required this.version,
    this.deviceDescription,
    this.protocol,
    this.protocolDescription,
    this.protocolAuto = false,
    this.voltage,
    this.vehicleResponded = false,
    this.vehicleError,
    Set<String>? unsupportedCommands,
  }) : unsupportedCommands = unsupportedCommands ?? <String>{};

  /// Full `ATZ`/`ATI` identity line, e.g. "ELM327 v1.5".
  final String identity;

  /// Version number only, e.g. "1.5". Empty if not recognised.
  final String version;

  /// `AT@1` reply, if supported.
  final String? deviceDescription;

  final ObdProtocol? protocol;

  /// `ATDP` reply, e.g. "AUTO, ISO 15765-4 (CAN 11/500)".
  final String? protocolDescription;

  /// True when the protocol was found by automatic search.
  final bool protocolAuto;

  /// Battery voltage measured at the OBD connector (`ATRV`).
  final double? voltage;

  /// False when the adapter works but no ECU answered (ignition off, etc.).
  final bool vehicleResponded;

  /// Why the vehicle did not respond, if it did not.
  final String? vehicleError;

  /// Optional AT commands the adapter rejected with `?`.
  final Set<String> unsupportedCommands;

  /// Heuristic: v1.5/v2.1 adapters that reject standard commands are almost
  /// always clones. They still work but need conservative settings.
  bool get likelyClone =>
      unsupportedCommands.isNotEmpty || version == '2.1' || version == '1.5';

  static final _versionRe = RegExp(r'ELM327\s*v?(\d+(?:\.\d+)*)', caseSensitive: false);

  /// Extracts "1.5" from lines such as "ELM327 v1.5".
  static (String identity, String version)? parseIdentity(Iterable<String> lines) {
    for (final line in lines) {
      final m = _versionRe.firstMatch(line);
      if (m != null) return (line.trim(), m.group(1)!);
    }
    for (final line in lines) {
      // Some compatible chips (STN11xx, OBDLink) identify differently.
      if (line.trim().isNotEmpty) return (line.trim(), '');
    }
    return null;
  }

  static double? parseVoltage(String line) {
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*V?', caseSensitive: false).firstMatch(line);
    return m == null ? null : double.tryParse(m.group(1)!);
  }
}
