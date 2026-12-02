/// Mode 01 / 02 PID definitions (SAE J1979).
library;

typedef PidDecoder = double Function(List<int> b);

enum PidGroup { status, engine, fuel, air, temperature, emissions, electrical, distance, calculated }

class PidDef {
  const PidDef(
    this.pid,
    this.name,
    this.unit,
    this.bytes,
    this.group, {
    this.decode,
    this.min = 0,
    this.max = 100,
    this.text,
    this.decimals = 1,
    this.calculated = false,
  });

  final int pid;
  final String name;
  final String unit;

  /// Data bytes after the PID byte.
  final int bytes;
  final PidGroup group;

  /// Numeric value, for chartable PIDs.
  final PidDecoder? decode;

  /// Display text, for bit-encoded / enumerated PIDs.
  final String Function(List<int> b)? text;

  final double min;
  final double max;
  final int decimals;

  /// A calculated value (formula over other PIDs), not read from the car.
  final bool calculated;

  bool get isNumeric => decode != null || calculated;

  String get hex => pid.toRadixString(16).padLeft(2, '0').toUpperCase();

  /// Value formatted with its unit, or the enumerated text.
  String format(List<int> b) {
    if (b.length < bytes) return '?';
    if (text != null) return text!(b);
    final v = decode!(b);
    return unit.isEmpty ? v.toStringAsFixed(decimals) : '${v.toStringAsFixed(decimals)} $unit';
  }
}

int _u16(List<int> b) => (b[0] << 8) | b[1];
double _pct(List<int> b) => b[0] * 100 / 255;
double _trim(List<int> b) => (b[0] - 128) * 100 / 128;
double _temp(List<int> b) => b[0] - 40.0;
double _lambda(List<int> b) => _u16(b) * 2 / 65536;

const fuelTypes = {
  0: 'Not available', 1: 'Gasoline', 2: 'Methanol', 3: 'Ethanol', 4: 'Diesel',
  5: 'LPG', 6: 'CNG', 7: 'Propane', 8: 'Electric', 9: 'Bifuel: gasoline',
  10: 'Bifuel: methanol', 11: 'Bifuel: ethanol', 12: 'Bifuel: LPG', 13: 'Bifuel: CNG',
  14: 'Bifuel: propane', 15: 'Bifuel: electricity', 16: 'Bifuel: electric and combustion',
  17: 'Hybrid gasoline', 18: 'Hybrid ethanol', 19: 'Hybrid diesel', 20: 'Hybrid electric',
  21: 'Hybrid electric and combustion', 22: 'Hybrid regenerative', 23: 'Bifuel: diesel',
};

const obdStandards = {
  1: 'OBD-II (California ARB)', 2: 'OBD (Federal EPA)', 3: 'OBD and OBD-II', 4: 'OBD-I',
  5: 'Not OBD compliant', 6: 'EOBD (Europe)', 7: 'EOBD and OBD-II', 8: 'EOBD and OBD',
  9: 'EOBD, OBD and OBD-II', 10: 'JOBD (Japan)', 11: 'JOBD and OBD-II', 12: 'JOBD and EOBD',
  13: 'JOBD, EOBD and OBD-II', 17: 'Engine Manufacturer Diagnostics (EMD)',
  18: 'EMD+', 19: 'Heavy Duty OBD (Child/Partial)', 20: 'Heavy Duty OBD',
  21: 'World Wide Harmonized OBD (WWH OBD)', 30: 'Korean OBD (KOBD)',
};

String _fuelSystem(List<int> b) {
  String one(int v) => switch (v) {
        0 => '—',
        1 => 'Open loop (engine cold)',
        2 => 'Closed loop',
        4 => 'Open loop (driving conditions)',
        8 => 'Open loop (system fault)',
        16 => 'Closed loop (feedback fault)',
        _ => 'Unknown ($v)',
      };
  return b[1] == 0 ? one(b[0]) : '${one(b[0])} / ${one(b[1])}';
}

const List<PidDef> mode01Pids = [
  PidDef(0x03, 'Fuel system status', '', 2, PidGroup.fuel, text: _fuelSystem),
  PidDef(0x04, 'Calculated engine load', '%', 1, PidGroup.engine, decode: _pct),
  PidDef(0x05, 'Coolant temperature', '°C', 1, PidGroup.temperature, decode: _temp, min: -40, max: 215, decimals: 0),
  PidDef(0x06, 'Short term fuel trim B1', '%', 1, PidGroup.fuel, decode: _trim, min: -100, max: 99.2),
  PidDef(0x07, 'Long term fuel trim B1', '%', 1, PidGroup.fuel, decode: _trim, min: -100, max: 99.2),
  PidDef(0x08, 'Short term fuel trim B2', '%', 1, PidGroup.fuel, decode: _trim, min: -100, max: 99.2),
  PidDef(0x09, 'Long term fuel trim B2', '%', 1, PidGroup.fuel, decode: _trim, min: -100, max: 99.2),
  PidDef(0x0A, 'Fuel pressure', 'kPa', 1, PidGroup.fuel, decode: _fuelPressure, max: 765, decimals: 0),
  PidDef(0x0B, 'Intake manifold pressure', 'kPa', 1, PidGroup.air, decode: _byte, max: 255, decimals: 0),
  PidDef(0x0C, 'Engine RPM', 'rpm', 2, PidGroup.engine, decode: _rpm, max: 8000, decimals: 0),
  PidDef(0x0D, 'Vehicle speed', 'km/h', 1, PidGroup.engine, decode: _byte, max: 255, decimals: 0),
  PidDef(0x0E, 'Timing advance', '°', 1, PidGroup.engine, decode: _timing, min: -64, max: 63.5),
  PidDef(0x0F, 'Intake air temperature', '°C', 1, PidGroup.temperature, decode: _temp, min: -40, max: 215, decimals: 0),
  PidDef(0x10, 'MAF air flow rate', 'g/s', 2, PidGroup.air, decode: _maf, max: 655.35, decimals: 2),
  PidDef(0x11, 'Throttle position', '%', 1, PidGroup.engine, decode: _pct),
  PidDef(0x14, 'O2 sensor B1S1 voltage', 'V', 2, PidGroup.emissions, decode: _o2v, max: 1.275, decimals: 3),
  PidDef(0x15, 'O2 sensor B1S2 voltage', 'V', 2, PidGroup.emissions, decode: _o2v, max: 1.275, decimals: 3),
  PidDef(0x16, 'O2 sensor B1S3 voltage', 'V', 2, PidGroup.emissions, decode: _o2v, max: 1.275, decimals: 3),
  PidDef(0x17, 'O2 sensor B1S4 voltage', 'V', 2, PidGroup.emissions, decode: _o2v, max: 1.275, decimals: 3),
  PidDef(0x18, 'O2 sensor B2S1 voltage', 'V', 2, PidGroup.emissions, decode: _o2v, max: 1.275, decimals: 3),
  PidDef(0x19, 'O2 sensor B2S2 voltage', 'V', 2, PidGroup.emissions, decode: _o2v, max: 1.275, decimals: 3),
  PidDef(0x1C, 'OBD standard', '', 1, PidGroup.status, text: _obdStandard),
  PidDef(0x1F, 'Run time since engine start', 's', 2, PidGroup.engine, decode: _u16d, max: 65535, decimals: 0),
  PidDef(0x21, 'Distance with MIL on', 'km', 2, PidGroup.distance, decode: _u16d, max: 65535, decimals: 0),
  PidDef(0x22, 'Fuel rail pressure (rel. vacuum)', 'kPa', 2, PidGroup.fuel, decode: _frpRel, max: 5177, decimals: 1),
  PidDef(0x23, 'Fuel rail gauge pressure', 'kPa', 2, PidGroup.fuel, decode: _frpGauge, max: 655350, decimals: 0),
  PidDef(0x24, 'O2 sensor 1 lambda (wide range)', 'λ', 4, PidGroup.emissions, decode: _lambda, max: 2, decimals: 3),
  PidDef(0x2C, 'Commanded EGR', '%', 1, PidGroup.emissions, decode: _pct),
  PidDef(0x2D, 'EGR error', '%', 1, PidGroup.emissions, decode: _trim, min: -100, max: 99.2),
  PidDef(0x2E, 'Commanded evaporative purge', '%', 1, PidGroup.emissions, decode: _pct),
  PidDef(0x2F, 'Fuel tank level', '%', 1, PidGroup.fuel, decode: _pct),
  PidDef(0x30, 'Warm-ups since codes cleared', '', 1, PidGroup.distance, decode: _byte, max: 255, decimals: 0),
  PidDef(0x31, 'Distance since codes cleared', 'km', 2, PidGroup.distance, decode: _u16d, max: 65535, decimals: 0),
  PidDef(0x33, 'Barometric pressure', 'kPa', 1, PidGroup.air, decode: _byte, max: 255, decimals: 0),
  PidDef(0x34, 'O2 sensor 1 lambda (current)', 'λ', 4, PidGroup.emissions, decode: _lambda, max: 2, decimals: 3),
  PidDef(0x3C, 'Catalyst temperature B1S1', '°C', 2, PidGroup.temperature, decode: _catTemp, min: -40, max: 6513.5, decimals: 0),
  PidDef(0x3D, 'Catalyst temperature B2S1', '°C', 2, PidGroup.temperature, decode: _catTemp, min: -40, max: 6513.5, decimals: 0),
  PidDef(0x42, 'Control module voltage', 'V', 2, PidGroup.electrical, decode: _volts, max: 20, decimals: 2),
  PidDef(0x43, 'Absolute load', '%', 2, PidGroup.engine, decode: _absLoad, max: 25700, decimals: 0),
  PidDef(0x44, 'Commanded air-fuel equivalence ratio', 'λ', 2, PidGroup.fuel, decode: _lambda, max: 2, decimals: 3),
  PidDef(0x45, 'Relative throttle position', '%', 1, PidGroup.engine, decode: _pct),
  PidDef(0x46, 'Ambient air temperature', '°C', 1, PidGroup.temperature, decode: _temp, min: -40, max: 215, decimals: 0),
  PidDef(0x47, 'Absolute throttle position B', '%', 1, PidGroup.engine, decode: _pct),
  PidDef(0x49, 'Accelerator pedal position D', '%', 1, PidGroup.engine, decode: _pct),
  PidDef(0x4A, 'Accelerator pedal position E', '%', 1, PidGroup.engine, decode: _pct),
  PidDef(0x4C, 'Commanded throttle actuator', '%', 1, PidGroup.engine, decode: _pct),
  PidDef(0x4D, 'Time run with MIL on', 'min', 2, PidGroup.distance, decode: _u16d, max: 65535, decimals: 0),
  PidDef(0x4E, 'Time since codes cleared', 'min', 2, PidGroup.distance, decode: _u16d, max: 65535, decimals: 0),
  PidDef(0x51, 'Fuel type', '', 1, PidGroup.status, text: _fuelType),
  PidDef(0x52, 'Ethanol fuel', '%', 1, PidGroup.fuel, decode: _pct),
  PidDef(0x59, 'Fuel rail absolute pressure', 'kPa', 2, PidGroup.fuel, decode: _frpGauge, max: 655350, decimals: 0),
  PidDef(0x5A, 'Relative accelerator pedal position', '%', 1, PidGroup.engine, decode: _pct),
  PidDef(0x5B, 'Hybrid battery remaining life', '%', 1, PidGroup.electrical, decode: _pct),
  PidDef(0x5C, 'Engine oil temperature', '°C', 1, PidGroup.temperature, decode: _temp, min: -40, max: 210, decimals: 0),
  PidDef(0x5D, 'Fuel injection timing', '°', 2, PidGroup.fuel, decode: _injTiming, min: -210, max: 302, decimals: 2),
  PidDef(0x5E, 'Engine fuel rate', 'L/h', 2, PidGroup.fuel, decode: _fuelRate, max: 3277, decimals: 2),
  PidDef(0x61, 'Driver demand torque', '%', 1, PidGroup.engine, decode: _torquePct, min: -125, max: 130, decimals: 0),
  PidDef(0x62, 'Actual engine torque', '%', 1, PidGroup.engine, decode: _torquePct, min: -125, max: 130, decimals: 0),
  PidDef(0x63, 'Engine reference torque', 'Nm', 2, PidGroup.engine, decode: _u16d, max: 65535, decimals: 0),
  PidDef(0xA6, 'Odometer', 'km', 4, PidGroup.distance, decode: _odometer, max: 429496729.5, decimals: 1),
];

double _byte(List<int> b) => b[0].toDouble();
double _u16d(List<int> b) => _u16(b).toDouble();
double _rpm(List<int> b) => _u16(b) / 4;
double _timing(List<int> b) => b[0] / 2 - 64;
double _maf(List<int> b) => _u16(b) / 100;
double _o2v(List<int> b) => b[0] / 200;
double _fuelPressure(List<int> b) => b[0] * 3.0;
double _frpRel(List<int> b) => _u16(b) * 0.079;
double _frpGauge(List<int> b) => _u16(b) * 10.0;
double _catTemp(List<int> b) => _u16(b) / 10 - 40;
double _volts(List<int> b) => _u16(b) / 1000;
double _absLoad(List<int> b) => _u16(b) * 100 / 255;
double _injTiming(List<int> b) => _u16(b) / 128 - 210;
double _fuelRate(List<int> b) => _u16(b) / 20;
double _torquePct(List<int> b) => b[0] - 125.0;
double _odometer(List<int> b) => ((b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3]) / 10;
String _obdStandard(List<int> b) => obdStandards[b[0]] ?? 'Code ${b[0]}';
String _fuelType(List<int> b) => fuelTypes[b[0]] ?? 'Code ${b[0]}';

final Map<int, PidDef> mode01ById = {for (final p in mode01Pids) p.pid: p};

/// Calculated values get ids from here up, outside the Mode 01 range.
const firstCalculatedPid = 0x1000;

final Map<int, PidDef> _calculated = {};

/// Any PID the app can show: Mode 01 or calculated.
PidDef? pidDefOf(int pid) => mode01ById[pid] ?? _calculated[pid];

bool isCalculatedPid(int pid) => pid >= firstCalculatedPid;

/// All chartable PIDs: numeric Mode 01 ones, then calculated ones.
Iterable<PidDef> get chartablePids sync* {
  yield* mode01Pids.where((p) => p.isNumeric);
  yield* _calculated.values;
}

void registerCalculatedPid(PidDef def) => _calculated[def.pid] = def;
void unregisterCalculatedPid(int pid) => _calculated.remove(pid);
void clearCalculatedPids() => _calculated.clear();

/// Data length of any Mode 01 PID, including the bit-encoded ones not in
/// [mode01Pids]; needed to split multi-PID replies. Null when unknown.
int? pidDataLength(int pid) {
  if (pid % 0x20 == 0) return 4; // supported-PID bitmaps
  final def = mode01ById[pid];
  if (def != null) return def.bytes;
  return switch (pid) {
    0x01 || 0x41 => 4,
    0x02 => 2,
    0x12 || 0x13 || 0x1D || 0x1E => 1,
    0x1A || 0x1B => 2,
    0x24 || 0x25 || 0x26 || 0x27 || 0x28 || 0x29 || 0x2A || 0x2B => 4,
    0x34 || 0x35 || 0x36 || 0x37 || 0x38 || 0x39 || 0x3A || 0x3B => 4,
    0x3E || 0x3F => 2,
    0x48 || 0x4B => 1,
    0x4F => 4,
    0x50 => 4,
    0x53 || 0x54 || 0x55 || 0x56 || 0x57 || 0x58 => 2,
    _ => null,
  };
}

/// Splits a Mode 01 (0x41) or Mode 02 (0x42) payload into PID -> data bytes.
Map<int, List<int>> splitPidPayload(List<int> data) {
  final out = <int, List<int>>{};
  if (data.isEmpty) return out;
  final isMode02 = data.first == 0x42;
  var i = 1;
  while (i < data.length) {
    final pid = data[i];
    final len = pidDataLength(pid);
    final start = i + 1 + (isMode02 ? 1 : 0); // Mode 02 has a frame number byte
    if (len == null || start + len > data.length) break;
    out[pid] = data.sublist(start, start + len);
    i = start + len;
  }
  return out;
}

/// Decodes a supported-PID bitmap reply (PID base 0x00, 0x20, ...).
Set<int> decodeSupportedBitmap(int base, List<int> b) {
  final out = <int>{};
  if (b.length < 4) return out;
  final mask = (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
  for (var i = 1; i <= 32; i++) {
    if (mask & (1 << (32 - i)) != 0) out.add(base + i);
  }
  return out;
}
