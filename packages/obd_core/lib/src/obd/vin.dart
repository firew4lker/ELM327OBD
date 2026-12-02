/// Basic offline VIN (ISO 3779) decoding: manufacturer, region, model year,
/// check digit.
class VinInfo {
  VinInfo._(this.vin, this.wmi, this.manufacturer, this.country, this.modelYears, this.checkDigitValid);

  final String vin;

  /// World Manufacturer Identifier (first 3 characters).
  final String wmi;
  final String? manufacturer;
  final String? country;

  /// Possible model years: the year code repeats every 30 years.
  final List<int> modelYears;

  /// North American check digit (position 9). Null when it cannot apply.
  final bool? checkDigitValid;

  bool get isWellFormed => vin.length == 17 && RegExp(r'^[A-HJ-NPR-Z0-9]{17}$').hasMatch(vin);

  static VinInfo decode(String raw, {int? currentYear}) {
    final vin = raw.trim().toUpperCase();
    final wmi = vin.length >= 3 ? vin.substring(0, 3) : vin;
    return VinInfo._(
      vin,
      wmi,
      _manufacturers[wmi],
      vin.isEmpty ? null : _country(vin),
      vin.length >= 10 ? _years(vin, currentYear ?? DateTime.now().year) : const [],
      vin.length == 17 ? _checkDigit(vin) : null,
    );
  }

  static String? _country(String vin) {
    final two = vin.length >= 2 ? vin.substring(0, 2) : vin;
    final c = vin[0];
    if (c == '1' || c == '4' || c == '5') return 'United States';
    if (c == '2') return 'Canada';
    if (c == '3') return two.compareTo('3X') <= 0 ? 'Mexico' : 'Central/South America';
    if (c == 'J') return 'Japan';
    if (c == 'K') return 'South Korea';
    if (c == 'L') return 'China';
    if (c == 'S') return two.compareTo('SM') <= 0 ? 'United Kingdom' : 'Europe';
    if (c == 'T') return two.compareTo('TH') <= 0 ? 'Switzerland' : (two.compareTo('TP') <= 0 ? 'Czech Republic' : 'Europe');
    if (c == 'V') return two.compareTo('VE') <= 0 ? 'Austria' : (two.compareTo('VR') <= 0 ? 'France' : 'Spain/Europe');
    if (c == 'W') return 'Germany';
    if (c == 'Y') return two.compareTo('YE') <= 0 ? 'Belgium' : (two.compareTo('YK') <= 0 ? 'Finland' : 'Sweden');
    if (c == 'Z') return 'Italy';
    if ('ABCDEFGH'.contains(c)) return 'Africa';
    if ('MNPR'.contains(c)) return 'Asia';
    if ('67'.contains(c)) return 'Oceania';
    if ('89'.contains(c)) return 'South America';
    if ('UX'.contains(c)) return 'Europe';
    return null;
  }

  static const _yearCodes = 'ABCDEFGHJKLMNPRSTVWXY123456789';

  static List<int> _years(String vin, int currentYear) {
    final i = _yearCodes.indexOf(vin[9]);
    if (i < 0) return const [];
    final years = [1980 + i, 2010 + i, 2040 + i].where((y) => y <= currentYear + 1).toList();
    // North American VINs: a letter in position 7 means 2010 or later.
    if (years.length > 1 && RegExp(r'[A-Z]').hasMatch(vin[6]) && '12345'.contains(vin[0])) {
      return years.where((y) => y >= 2010).toList();
    }
    return years.reversed.toList();
  }

  static bool? _checkDigit(String vin) {
    const weights = [8, 7, 6, 5, 4, 3, 2, 10, 0, 9, 8, 7, 6, 5, 4, 3, 2];
    int value(String ch) {
      if (RegExp(r'\d').hasMatch(ch)) return int.parse(ch);
      const map = {
        'A': 1, 'B': 2, 'C': 3, 'D': 4, 'E': 5, 'F': 6, 'G': 7, 'H': 8,
        'J': 1, 'K': 2, 'L': 3, 'M': 4, 'N': 5, 'P': 7, 'R': 9,
        'S': 2, 'T': 3, 'U': 4, 'V': 5, 'W': 6, 'X': 7, 'Y': 8, 'Z': 9,
      };
      return map[ch] ?? -1;
    }

    var sum = 0;
    for (var i = 0; i < 17; i++) {
      final v = value(vin[i]);
      if (v < 0) return false;
      sum += v * weights[i];
    }
    final r = sum % 11;
    final expected = r == 10 ? 'X' : '$r';
    return vin[8] == expected;
  }

  static const _manufacturers = {
    '1FA': 'Ford', '1FM': 'Ford', '1FT': 'Ford trucks', '1G1': 'Chevrolet', '1GC': 'Chevrolet trucks',
    '1HG': 'Honda', '1J4': 'Jeep', '1N4': 'Nissan', '2HG': 'Honda', '2T1': 'Toyota', '3VW': 'Volkswagen',
    '4T1': 'Toyota', '5YJ': 'Tesla', 'JF1': 'Subaru', 'JHM': 'Honda', 'JM1': 'Mazda', 'JN1': 'Nissan',
    'JT2': 'Toyota', 'JTD': 'Toyota', 'JTE': 'Toyota', 'KMH': 'Hyundai', 'KNA': 'Kia', 'KND': 'Kia',
    'NMT': 'Toyota', 'SAJ': 'Jaguar', 'SAL': 'Land Rover', 'SB1': 'Toyota', 'TMB': 'Škoda',
    'TRU': 'Audi', 'U5Y': 'Kia', 'VF1': 'Renault', 'VF3': 'Peugeot', 'VF7': 'Citroën', 'VNK': 'Toyota',
    'VR3': 'Peugeot', 'VSS': 'SEAT', 'W0L': 'Opel', 'WAU': 'Audi', 'WBA': 'BMW', 'WBS': 'BMW M',
    'WDB': 'Mercedes-Benz', 'WDD': 'Mercedes-Benz', 'WMW': 'MINI', 'WP0': 'Porsche',
    'WV1': 'Volkswagen Commercial', 'WV2': 'Volkswagen Commercial', 'WVW': 'Volkswagen',
    'YS3': 'Saab', 'YV1': 'Volvo', 'ZAR': 'Alfa Romeo', 'ZFA': 'Fiat', 'ZFF': 'Ferrari',
  };
}
