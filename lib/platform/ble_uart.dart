/// Picks the serial (UART-over-GATT) service and characteristics of a BLE
/// OBD adapter. Pure Dart so it can be unit-tested without Bluetooth.
library;

/// A GATT characteristic as seen by the picker.
class GattChar {
  const GattChar(this.uuid, {this.notify = false, this.indicate = false, this.write = false, this.writeNoResponse = false});
  final String uuid;
  final bool notify;
  final bool indicate;
  final bool write;
  final bool writeNoResponse;
}

class GattService {
  const GattService(this.uuid, this.characteristics);
  final String uuid;
  final List<GattChar> characteristics;
}

/// The chosen UART endpoints.
class BleUart {
  const BleUart({
    required this.service,
    required this.notifyChar,
    required this.writeChar,
    required this.useIndicate,
    required this.writeWithoutResponse,
  });

  final String service;

  /// Characteristic the adapter sends replies on.
  final String notifyChar;

  /// Characteristic commands are written to.
  final String writeChar;
  final bool useIndicate;
  final bool writeWithoutResponse;

  @override
  String toString() => 'service $service, rx $notifyChar, tx $writeChar';
}

/// Expands 16-bit UUIDs ("fff0") to the full form; lower-case.
String normalizeUuid(String uuid) {
  final u = uuid.toLowerCase().trim();
  if (RegExp(r'^[0-9a-f]{4}$').hasMatch(u)) return '0000$u-0000-1000-8000-00805f9b34fb';
  if (RegExp(r'^[0-9a-f]{8}$').hasMatch(u)) return '$u-0000-1000-8000-00805f9b34fb';
  return u;
}

/// Layouts used by common ELM327 BLE adapters, tried first.
const knownUartServices = {
  '0000fff0-0000-1000-8000-00805f9b34fb': 'FFF0 (most clones)',
  '0000ffe0-0000-1000-8000-00805f9b34fb': 'FFE0 (HM-10 style)',
  '000018f0-0000-1000-8000-00805f9b34fb': '18F0 (vLinker, others)',
  '6e400001-b5a3-f393-e0a9-e50e24dcca9e': 'Nordic UART',
  'e7810a71-73ae-499d-8c15-faa9aef0c3f2': 'Vgate / iCar',
};

/// Standard services that are never the serial link.
const _ignoredServices = {
  '00001800-0000-1000-8000-00805f9b34fb', // Generic Access
  '00001801-0000-1000-8000-00805f9b34fb', // Generic Attribute
  '0000180a-0000-1000-8000-00805f9b34fb', // Device Information
  '0000180f-0000-1000-8000-00805f9b34fb', // Battery
};

/// Returns the best UART candidate, or null if the device has none.
BleUart? pickUart(List<GattService> services) {
  BleUart? best;
  var bestScore = -1;
  for (final s in services) {
    final su = normalizeUuid(s.uuid);
    if (_ignoredServices.contains(su)) continue;
    GattChar? rx;
    GattChar? tx;
    for (final c in s.characteristics) {
      if (rx == null && (c.notify || c.indicate)) rx = c;
      if (tx == null && (c.writeNoResponse || c.write)) tx = c;
    }
    if (rx == null || tx == null) continue;
    var score = knownUartServices.containsKey(su) ? 10 : 1;
    if (rx.notify) score++; // notifications are faster than indications
    if (score > bestScore) {
      bestScore = score;
      best = BleUart(
        service: su,
        notifyChar: normalizeUuid(rx.uuid),
        writeChar: normalizeUuid(tx.uuid),
        useIndicate: !rx.notify,
        writeWithoutResponse: tx.writeNoResponse,
      );
    }
  }
  return best;
}

/// Name fragments of common OBD adapters, to list them first when scanning.
bool looksLikeObdAdapter(String? name) {
  if (name == null || name.isEmpty) return false;
  final n = name.toLowerCase();
  const hints = [
    'obd', 'elm', 'vgate', 'icar', 'obdlink', 'veepeak', 'vlink', 'v-link', 'vlinker',
    'konnwei', 'kw9', 'carista', 'ios-vlink', 'android-vlink', 'v-checker', 'thinkcar', 'autel',
  ];
  return hints.any(n.contains);
}
