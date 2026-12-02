import 'obd_message.dart';

enum DtcKind {
  stored('Stored', 'Confirmed fault. The check engine light may be on.'),
  pending('Pending', 'Detected once; confirmed if it happens again on a later drive.'),
  permanent('Permanent', 'Stays until the ECU itself confirms the repair; clearing cannot remove it.');

  const DtcKind(this.label, this.explanation);
  final String label;
  final String explanation;
}

/// One diagnostic trouble code reported by one ECU.
class Dtc {
  Dtc({required this.code, required this.kind, required this.ecu});

  final String code;
  final DtcKind kind;
  final String ecu;

  String get description => DtcDatabase.describe(code);
  String get system => DtcDatabase.system(code);
  bool get isManufacturerSpecific => DtcDatabase.isManufacturerSpecific(code);

  @override
  bool operator ==(Object other) =>
      other is Dtc && other.code == code && other.kind == kind && other.ecu == ecu;

  @override
  int get hashCode => Object.hash(code, kind, ecu);

  @override
  String toString() => '$code (${kind.label}, $ecu)';
}

/// Decodes the two DTC bytes into "P0301" form (SAE J2012).
String decodeDtc(int a, int b) {
  const letters = ['P', 'C', 'B', 'U'];
  final letter = letters[a >> 6];
  final d1 = (a >> 4) & 0x03;
  final d2 = a & 0x0F;
  final d3 = b >> 4;
  final d4 = b & 0x0F;
  String h(int v) => v.toRadixString(16).toUpperCase();
  return '$letter$d1${h(d2)}${h(d3)}${h(d4)}';
}

/// Extracts DTCs from Mode 03/07/0A replies.
List<Dtc> parseDtcResponses(List<EcuResponse> responses, DtcKind kind) {
  final sid = switch (kind) {
    DtcKind.stored => 0x43,
    DtcKind.pending => 0x47,
    DtcKind.permanent => 0x4A,
  };
  final result = <Dtc>[];
  for (final r in responses) {
    if (r.serviceId != sid) continue;
    final pairs = <(int, int)>[];
    if (r.isCan) {
      // [sid, count, A1, B1, A2, B2, ...]
      if (r.data.length < 2) continue;
      final count = r.data[1];
      final bytes = r.data.sublist(2);
      for (var i = 0; i + 1 < bytes.length && pairs.length < count; i += 2) {
        pairs.add((bytes[i], bytes[i + 1]));
      }
    } else {
      // Legacy: each frame is [sid, A1, B1, A2, B2, A3, B3], zero-padded.
      for (final f in r.frames) {
        if (f.isEmpty || f.first != sid) continue;
        for (var i = 1; i + 1 < f.length; i += 2) {
          pairs.add((f[i], f[i + 1]));
        }
      }
    }
    for (final (a, b) in pairs) {
      if (a == 0 && b == 0) continue;
      final dtc = Dtc(code: decodeDtc(a, b), kind: kind, ecu: r.ecu);
      if (!result.contains(dtc)) result.add(dtc);
    }
  }
  return result;
}

/// Descriptions for generic (SAE/ISO-standardised) codes. Manufacturer
/// codes (P1xxx, P3xxx partly, B1/C1/U1…) get a category only.
class DtcDatabase {
  DtcDatabase._();

  static bool isManufacturerSpecific(String code) {
    if (code.length != 5) return false;
    final letter = code[0];
    final d1 = code[1];
    if (letter == 'P') return d1 == '1' || (d1 == '3' && code[2].compareTo('4') < 0);
    return d1 == '1' || d1 == '2';
  }

  static String system(String code) {
    if (code.length != 5) return 'Unknown';
    switch (code[0]) {
      case 'P':
        return switch (code[2]) {
          '0' || '1' || '2' => 'Fuel and air metering',
          '3' => 'Ignition system or misfire',
          '4' => 'Auxiliary emission controls',
          '5' => 'Speed, idle control and auxiliary inputs',
          '6' => 'Computer and output circuits',
          '7' || '8' || '9' => 'Transmission',
          'A' || 'B' || 'C' => 'Hybrid propulsion',
          _ => 'Powertrain',
        };
      case 'C':
        return 'Chassis';
      case 'B':
        return 'Body';
      case 'U':
        return 'Network communication';
    }
    return 'Unknown';
  }

  static String describe(String code) {
    final exact = _generic[code];
    if (exact != null) return exact;
    final rule = _byRule(code);
    if (rule != null) return rule;
    if (isManufacturerSpecific(code)) return 'Manufacturer-specific code (${system(code)})';
    return 'Generic code, no description available (${system(code)})';
  }

  static const _o2Suffix = [
    'Circuit',
    'Circuit Low Voltage',
    'Circuit High Voltage',
    'Circuit Slow Response',
    'Circuit No Activity Detected',
    'Heater Circuit',
  ];

  static String? _byRule(String code) {
    if (code[0] != 'P' || code[1] != '0') return null;
    // Only all-digit codes follow these numeric patterns.
    final dec = int.tryParse(code.substring(2));

    // O2 sensors P0130-P0167: 6 codes per sensor.
    const o2 = {
      130: 'Bank 1 Sensor 1', 136: 'Bank 1 Sensor 2', 142: 'Bank 1 Sensor 3',
      150: 'Bank 2 Sensor 1', 156: 'Bank 2 Sensor 2', 162: 'Bank 2 Sensor 3',
    };
    for (final e in o2.entries) {
      if (dec != null && dec >= e.key && dec < e.key + 6) {
        return 'O2 Sensor ${_o2Suffix[dec - e.key]} (${e.value})';
      }
    }
    if (dec != null) {
      if (dec >= 301 && dec <= 312) return 'Cylinder ${dec - 300} Misfire Detected';
      if (dec >= 201 && dec <= 212) return 'Injector Circuit/Open - Cylinder ${dec - 200}';
      if (dec >= 351 && dec <= 362) {
        final coil = String.fromCharCode('A'.codeUnitAt(0) + dec - 351);
        return 'Ignition Coil "$coil" Primary/Secondary Circuit';
      }
      if (dec >= 731 && dec <= 735) return 'Gear ${dec - 730} Incorrect Ratio';
    }
    return null;
  }

  static const Map<String, String> _generic = {
    'P0010': '"A" Camshaft Position Actuator Circuit (Bank 1)',
    'P0011': '"A" Camshaft Position - Timing Over-Advanced or System Performance (Bank 1)',
    'P0012': '"A" Camshaft Position - Timing Over-Retarded (Bank 1)',
    'P0013': '"B" Camshaft Position Actuator Circuit (Bank 1)',
    'P0014': '"B" Camshaft Position - Timing Over-Advanced or System Performance (Bank 1)',
    'P0016': 'Crankshaft Position - Camshaft Position Correlation (Bank 1 Sensor A)',
    'P0017': 'Crankshaft Position - Camshaft Position Correlation (Bank 1 Sensor B)',
    'P0030': 'HO2S Heater Control Circuit (Bank 1 Sensor 1)',
    'P0036': 'HO2S Heater Control Circuit (Bank 1 Sensor 2)',
    'P0087': 'Fuel Rail/System Pressure - Too Low',
    'P0088': 'Fuel Rail/System Pressure - Too High',
    'P0100': 'Mass or Volume Air Flow Circuit',
    'P0101': 'Mass or Volume Air Flow Circuit Range/Performance',
    'P0102': 'Mass or Volume Air Flow Circuit Low Input',
    'P0103': 'Mass or Volume Air Flow Circuit High Input',
    'P0105': 'Manifold Absolute Pressure/Barometric Pressure Circuit',
    'P0106': 'Manifold Absolute Pressure/Barometric Pressure Circuit Range/Performance',
    'P0107': 'Manifold Absolute Pressure/Barometric Pressure Circuit Low Input',
    'P0108': 'Manifold Absolute Pressure/Barometric Pressure Circuit High Input',
    'P0110': 'Intake Air Temperature Circuit',
    'P0112': 'Intake Air Temperature Circuit Low Input',
    'P0113': 'Intake Air Temperature Circuit High Input',
    'P0115': 'Engine Coolant Temperature Circuit',
    'P0116': 'Engine Coolant Temperature Circuit Range/Performance',
    'P0117': 'Engine Coolant Temperature Circuit Low Input',
    'P0118': 'Engine Coolant Temperature Circuit High Input',
    'P0120': 'Throttle/Pedal Position Sensor/Switch "A" Circuit',
    'P0121': 'Throttle/Pedal Position Sensor/Switch "A" Circuit Range/Performance',
    'P0122': 'Throttle/Pedal Position Sensor/Switch "A" Circuit Low Input',
    'P0123': 'Throttle/Pedal Position Sensor/Switch "A" Circuit High Input',
    'P0125': 'Insufficient Coolant Temperature for Closed Loop Fuel Control',
    'P0128': 'Coolant Thermostat (Coolant Temperature Below Thermostat Regulating Temperature)',
    'P0171': 'System Too Lean (Bank 1)',
    'P0172': 'System Too Rich (Bank 1)',
    'P0174': 'System Too Lean (Bank 2)',
    'P0175': 'System Too Rich (Bank 2)',
    'P0190': 'Fuel Rail Pressure Sensor Circuit',
    'P0200': 'Injector Circuit/Open',
    'P0217': 'Engine Coolant Over Temperature Condition',
    'P0219': 'Engine Overspeed Condition',
    'P0220': 'Throttle/Pedal Position Sensor/Switch "B" Circuit',
    'P0230': 'Fuel Pump Primary Circuit',
    'P0234': 'Turbocharger/Supercharger "A" Overboost Condition',
    'P0299': 'Turbocharger/Supercharger "A" Underboost Condition',
    'P0300': 'Random/Multiple Cylinder Misfire Detected',
    'P0325': 'Knock Sensor 1 Circuit (Bank 1 or Single Sensor)',
    'P0327': 'Knock Sensor 1 Circuit Low Input (Bank 1 or Single Sensor)',
    'P0328': 'Knock Sensor 1 Circuit High Input (Bank 1 or Single Sensor)',
    'P0330': 'Knock Sensor 2 Circuit (Bank 2)',
    'P0335': 'Crankshaft Position Sensor "A" Circuit',
    'P0336': 'Crankshaft Position Sensor "A" Circuit Range/Performance',
    'P0340': 'Camshaft Position Sensor "A" Circuit (Bank 1 or Single Sensor)',
    'P0341': 'Camshaft Position Sensor "A" Circuit Range/Performance (Bank 1 or Single Sensor)',
    'P0380': 'Glow Plug/Heater Circuit "A"',
    'P0400': 'Exhaust Gas Recirculation "A" Flow',
    'P0401': 'Exhaust Gas Recirculation "A" Flow Insufficient Detected',
    'P0402': 'Exhaust Gas Recirculation "A" Flow Excessive Detected',
    'P0403': 'Exhaust Gas Recirculation "A" Control Circuit',
    'P0404': 'Exhaust Gas Recirculation "A" Control Circuit Range/Performance',
    'P0410': 'Secondary Air Injection System',
    'P0420': 'Catalyst System Efficiency Below Threshold (Bank 1)',
    'P0430': 'Catalyst System Efficiency Below Threshold (Bank 2)',
    'P0440': 'Evaporative Emission System',
    'P0441': 'Evaporative Emission System Incorrect Purge Flow',
    'P0442': 'Evaporative Emission System Leak Detected (Small Leak)',
    'P0443': 'Evaporative Emission System Purge Control Valve Circuit',
    'P0446': 'Evaporative Emission System Vent Control Circuit',
    'P0455': 'Evaporative Emission System Leak Detected (Large Leak)',
    'P0456': 'Evaporative Emission System Leak Detected (Very Small Leak)',
    'P0457': 'Evaporative Emission System Leak Detected (Fuel Cap Loose/Off)',
    'P0460': 'Fuel Level Sensor "A" Circuit',
    'P0480': 'Fan 1 Control Circuit',
    'P0500': 'Vehicle Speed Sensor "A"',
    'P0505': 'Idle Air Control System',
    'P0506': 'Idle Air Control System RPM Lower Than Expected',
    'P0507': 'Idle Air Control System RPM Higher Than Expected',
    'P0520': 'Engine Oil Pressure Sensor/Switch Circuit',
    'P0560': 'System Voltage',
    'P0562': 'System Voltage Low',
    'P0563': 'System Voltage High',
    'P0571': 'Brake Switch "A" Circuit',
    'P0600': 'Serial Communication Link',
    'P0601': 'Internal Control Module Memory Check Sum Error',
    'P0603': 'Internal Control Module Keep Alive Memory (KAM) Error',
    'P0604': 'Internal Control Module Random Access Memory (RAM) Error',
    'P0605': 'Internal Control Module Read Only Memory (ROM) Error',
    'P0606': 'Control Module Processor',
    'P0670': 'Glow Plug Control Module Control Circuit',
    'P0700': 'Transmission Control System (MIL Request)',
    'P0705': 'Transmission Range Sensor "A" Circuit (PRNDL Input)',
    'P0715': 'Input/Turbine Speed Sensor "A" Circuit',
    'P0720': 'Output Shaft Speed Sensor Circuit',
    'P0730': 'Incorrect Gear Ratio',
    'P0736': 'Reverse Incorrect Ratio',
    'P0740': 'Torque Converter Clutch Circuit/Open',
    'P0750': 'Shift Solenoid "A"',
    'P2002': 'Particulate Filter Efficiency Below Threshold (Bank 1)',
    'P2096': 'Post Catalyst Fuel Trim System Too Lean (Bank 1)',
    'P2097': 'Post Catalyst Fuel Trim System Too Rich (Bank 1)',
    'P2187': 'System Too Lean at Idle (Bank 1)',
    'P2188': 'System Too Rich at Idle (Bank 1)',
    'P2195': 'O2 Sensor Signal Biased/Stuck Lean (Bank 1 Sensor 1)',
    'P2196': 'O2 Sensor Signal Biased/Stuck Rich (Bank 1 Sensor 1)',
    'P2270': 'O2 Sensor Signal Biased/Stuck Lean (Bank 1 Sensor 2)',
    'P2271': 'O2 Sensor Signal Biased/Stuck Rich (Bank 1 Sensor 2)',
    'P242F': 'Diesel Particulate Filter Restriction - Ash Accumulation',
    'P2463': 'Diesel Particulate Filter Restriction - Soot Accumulation',
    'U0001': 'High Speed CAN Communication Bus',
    'U0073': 'Control Module Communication Bus "A" Off',
    'U0100': 'Lost Communication With ECM/PCM "A"',
    'U0101': 'Lost Communication With TCM',
    'U0121': 'Lost Communication With Anti-Lock Brake System (ABS) Control Module',
    'U0140': 'Lost Communication With Body Control Module',
    'U0155': 'Lost Communication With Instrument Panel Cluster (IPC) Control Module',
  };
}
