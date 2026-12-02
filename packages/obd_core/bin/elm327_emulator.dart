// Runs the built-in ELM327 emulator as a fake Wi-Fi adapter.
//
//   dart run bin/elm327_emulator.dart [--port 35000] [--clone] [--ignition-off]
//
// Then connect the app (Wi-Fi/TCP) to 127.0.0.1:35000, or test with:
//   nc 127.0.0.1 35000      (type ATZ, 0100, 03, 0902 …)
import 'dart:convert';
import 'dart:io';

import 'package:obd_core/obd_core.dart';

Future<void> main(List<String> args) async {
  var port = 35000;
  final i = args.indexOf('--port');
  if (i >= 0 && i + 1 < args.length) port = int.parse(args[i + 1]);
  final clone = args.contains('--clone');
  final ignitionOff = args.contains('--ignition-off');

  final server = await ServerSocket.bind(InternetAddress.anyIPv4, port);
  stdout.writeln('ELM327 emulator listening on ${server.address.address}:$port'
      '${clone ? ' (clone mode)' : ''}${ignitionOff ? ' (ignition off)' : ''}');

  await for (final client in server) {
    final who = '${client.remoteAddress.address}:${client.remotePort}';
    stdout.writeln('Client connected: $who');
    final emulator = Elm327Emulator(
      identity: clone ? 'ELM327 v2.1' : 'ELM327 v1.5',
      rejectedCommands: clone ? {'ATAT2', 'AT@1'} : null,
      ignitionOn: !ignitionOff,
    );
    final line = StringBuffer();
    client.listen(
      (data) async {
        for (final ch in latin1.decode(data, allowInvalid: true).split('')) {
          if (ch == '\r' || ch == '\n') {
            // Accept LF-only input from terminals like nc.
            if (ch == '\n' && line.isEmpty) continue;
            final cmd = line.toString();
            line.clear();
            final reply = emulator.process(cmd);
            await Future<void>.delayed(Duration(
                milliseconds: emulator.lastCommandWasReset ? 500 : 30));
            stdout.writeln('$who  $cmd -> ${reply.replaceAll('\r', r'\r')}');
            client.add(latin1.encode(reply));
          } else {
            line.write(ch);
          }
        }
      },
      onDone: () => stdout.writeln('Client disconnected: $who'),
      onError: (Object e) => stdout.writeln('Client error $who: $e'),
    );
  }
}
