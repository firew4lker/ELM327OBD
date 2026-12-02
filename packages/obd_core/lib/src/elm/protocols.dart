/// ELM327 protocol numbers as used by `ATSP n` / `ATDPN`.
enum ObdProtocol {
  auto(0, 'Automatic'),
  j1850Pwm(1, 'SAE J1850 PWM (41.6 kbaud)'),
  j1850Vpw(2, 'SAE J1850 VPW (10.4 kbaud)'),
  iso9141(3, 'ISO 9141-2 (5 baud init)'),
  kwp5Baud(4, 'ISO 14230-4 KWP (5 baud init)'),
  kwpFast(5, 'ISO 14230-4 KWP (fast init)'),
  can11_500(6, 'ISO 15765-4 CAN (11 bit ID, 500 kbaud)'),
  can29_500(7, 'ISO 15765-4 CAN (29 bit ID, 500 kbaud)'),
  can11_250(8, 'ISO 15765-4 CAN (11 bit ID, 250 kbaud)'),
  can29_250(9, 'ISO 15765-4 CAN (29 bit ID, 250 kbaud)'),
  j1939(10, 'SAE J1939 CAN (29 bit ID, 250 kbaud)'),
  user1(11, 'User1 CAN (11 bit ID, 125 kbaud)'),
  user2(12, 'User2 CAN (11 bit ID, 50 kbaud)');

  const ObdProtocol(this.number, this.description);

  final int number;
  final String description;

  /// The hex digit used in `ATSP` / reported by `ATDPN`.
  String get code => number.toRadixString(16).toUpperCase();

  bool get isCan => number >= 6;

  static ObdProtocol? fromNumber(int n) {
    for (final p in values) {
      if (p.number == n) return p;
    }
    return null;
  }

  /// Parses an `ATDPN` reply such as `A6` (auto, found protocol 6) or `6`.
  static (ObdProtocol?, bool) parseDpn(String reply) {
    var s = reply.trim().toUpperCase();
    var auto = false;
    if (s.length == 2 && s.startsWith('A')) {
      auto = true;
      s = s.substring(1);
    }
    final n = int.tryParse(s, radix: 16);
    return (n == null ? null : fromNumber(n), auto);
  }
}
