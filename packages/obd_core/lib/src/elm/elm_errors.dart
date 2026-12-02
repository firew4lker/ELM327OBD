/// Error replies an ELM327 can give instead of (or along with) data.
enum ElmError {
  noData('NO DATA', 'The vehicle did not answer this request'),
  unknownCommand('?', 'The adapter did not understand the command'),
  unableToConnect('UNABLE TO CONNECT', 'No supported protocol found. Is the ignition on?'),
  busInitError('BUS INIT: ERROR', 'Bus initialisation failed (ISO 9141 / KWP)'),
  canError('CAN ERROR', 'CAN bus problem: wrong protocol or wiring'),
  busBusy('BUS BUSY', 'The bus is too busy to send'),
  busError('BUS ERROR', 'Generic bus error'),
  dataError('DATA ERROR', 'Response had an invalid checksum or format'),
  rxError('<RX ERROR', 'Receive error'),
  fbError('FB ERROR', 'Feedback error (wiring problem)'),
  stopped('STOPPED', 'The adapter was interrupted'),
  bufferFull('BUFFER FULL', 'The adapter buffer overflowed'),
  lvReset('LV RESET', 'The adapter reset due to low voltage'),
  actAlert('ACT ALERT', 'No activity: the adapter is going to sleep'),
  error('ERROR', 'Unspecified adapter error');

  const ElmError(this.reply, this.explanation);

  final String reply;
  final String explanation;

  /// Classifies one response line, or returns null when it is not an error.
  static ElmError? classify(String line) {
    final s = line.trim().toUpperCase();
    if (s.isEmpty) return null;
    if (s == '?') return unknownCommand;
    if (s.contains('NO DATA')) return noData;
    if (s.contains('UNABLE TO CONNECT')) return unableToConnect;
    if (s.contains('BUS INIT') && s.contains('ERROR')) return busInitError;
    if (s.contains('CAN ERROR')) return canError;
    if (s.contains('BUS BUSY')) return busBusy;
    if (s.contains('BUS ERROR')) return busError;
    if (s.contains('DATA ERROR')) return dataError;
    if (s.contains('RX ERROR')) return rxError;
    if (s.contains('FB ERROR')) return fbError;
    if (s == 'STOPPED') return stopped;
    if (s.contains('BUFFER FULL')) return bufferFull;
    if (s.contains('LV RESET')) return lvReset;
    if (s.contains('ACT ALERT')) return actAlert;
    if (s == 'ERROR' || s.startsWith('ERR')) return error;
    return null;
  }
}

/// Thrown when the adapter does not finish its reply (no `>` prompt) in time.
class ElmTimeoutException implements Exception {
  ElmTimeoutException(this.command, this.timeout);
  final String command;
  final Duration timeout;

  @override
  String toString() =>
      'No reply to "$command" within ${timeout.inMilliseconds} ms';
}

/// Thrown by [ElmResponse.throwIfError] and when the link is not usable.
class ElmException implements Exception {
  ElmException(this.message, {this.error, this.command});
  final String message;
  final ElmError? error;
  final String? command;

  @override
  String toString() => command == null ? message : '$command: $message';
}
