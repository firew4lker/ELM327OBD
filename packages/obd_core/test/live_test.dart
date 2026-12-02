import 'dart:io';

import 'package:obd_core/obd_core.dart';
import 'package:test/test.dart';

Future<(ObdClient, DataStore, Elm327Emulator)> setup({
  Elm327Emulator? emulator,
  Duration latency = Duration.zero,
}) async {
  final emu = emulator ?? Elm327Emulator();
  final elm = Elm327(EmulatorTransport(emulator: emu, latency: latency));
  await elm.open();
  final client = ObdClient(elm, await elm.initialize());
  return (client, DataStore(), emu);
}

Future<void> runFor(PidPoller p, Duration d) async {
  p.start();
  await Future<void>.delayed(d);
  await p.stop();
}

void main() {
  group('PidSeries', () {
    test('ring buffer wraps and keeps order', () {
      final s = PidSeries(0x0C, capacity: 4);
      for (var i = 0; i < 6; i++) {
        s.add(i.toDouble(), i * 10.0);
      }
      expect(s.length, 4);
      expect(s.totalSamples, 6);
      expect([for (var i = 0; i < s.length; i++) s.timeAt(i)], [2, 3, 4, 5]);
      expect(s.latestValue, 50);
    });

    test('lowerBound, stats and rate', () {
      final s = PidSeries(0x0D, capacity: 100);
      for (var i = 0; i < 50; i++) {
        s.add(i * 0.1, i.toDouble());
      }
      expect(s.lowerBound(2.0), 20);
      final st = s.statsSince(4.0)!;
      expect(st.min, 40);
      expect(st.max, 49);
      expect(st.count, 10);
      expect(s.rateHz(4.9, window: 1), 11); // 3.9 .. 4.9 inclusive
    });
  });

  group('PidPoller', () {
    test('de-duplicates PIDs and keeps the highest priority', () async {
      final (client, store, _) = await setup();
      final p = PidPoller(client, store)
        ..subscribe('chart1', {0x0C: PollPriority.low, 0x0D: PollPriority.normal})
        ..subscribe('chart2', {0x0C: PollPriority.high});
      expect(p.effective, {0x0C: PollPriority.high, 0x0D: PollPriority.normal});
      p.unsubscribe('chart2');
      expect(p.effective[0x0C], PollPriority.low);
    });

    test('batches PIDs into multi-PID requests', () async {
      final (client, store, emu) = await setup();
      final pids = [0x04, 0x05, 0x0C, 0x0D, 0x0F, 0x11];
      final p = PidPoller(client, store)..subscribe('t', {for (final x in pids) x: PollPriority.high});
      final before = emu.obdRequests;
      await runFor(p, const Duration(milliseconds: 300));
      final requests = emu.obdRequests - before;
      for (final pid in pids) {
        expect(store[pid]!.length, greaterThan(5), reason: 'PID $pid');
      }
      // One request carries all six PIDs (plus the supported-PID scan).
      expect(store[0x0C]!.length, greaterThanOrEqualTo(requests - 3));
      expect(p.stats.batching, isTrue);
    });

    test('priorities: low PIDs are polled about 8x less often', () async {
      final (client, store, _) = await setup();
      final p = PidPoller(client, store)
        ..subscribe('t', {0x0C: PollPriority.high, 0x2F: PollPriority.low});
      await runFor(p, const Duration(milliseconds: 400));
      final high = store[0x0C]!.length;
      final low = store[0x2F]!.length;
      expect(high, greaterThan(40));
      expect(high / low, inInclusiveRange(5, 10));
    });

    test('values are decoded', () async {
      final (client, store, _) = await setup();
      final p = PidPoller(client, store)..subscribe('t', {0x0C: PollPriority.high, 0x2F: PollPriority.high});
      await runFor(p, const Duration(milliseconds: 100));
      expect(store[0x2F]!.latestValue, closeTo(63, 0.5));
      expect(store[0x0C]!.latestValue, inInclusiveRange(700, 3000));
    });

    test('falls back to single-PID requests when multi-PID is rejected', () async {
      final (client, store, _) = await setup(emulator: Elm327Emulator()..rejectMultiPid = true);
      final p = PidPoller(client, store)..subscribe('t', {0x0C: PollPriority.high, 0x0D: PollPriority.high});
      await runFor(p, const Duration(milliseconds: 300));
      expect(p.stats.batching, isFalse);
      expect(store[0x0C]!.length, greaterThan(5));
      expect(store[0x0D]!.length, greaterThan(5));
      expect(p.stats.unavailable, isEmpty);
    });

    test('drops the response-count hint when the adapter rejects it', () async {
      final (client, store, _) = await setup(emulator: Elm327Emulator()..rejectResponseHint = true);
      final p = PidPoller(client, store)..subscribe('t', {0x0C: PollPriority.high});
      await runFor(p, const Duration(milliseconds: 200));
      expect(p.stats.responseHint, isFalse);
      expect(store[0x0C]!.length, greaterThan(5));
      expect(p.lastError, isNull);
    });

    test('drops PIDs the vehicle never answers', () async {
      final (client, store, _) = await setup();
      final p = PidPoller(client, store)..subscribe('t', {0x0C: PollPriority.high, 0x0A: PollPriority.high});
      await runFor(p, const Duration(milliseconds: 300));
      expect(p.stats.unavailable, {0x0A});
      expect(store[0x0C]!.length, greaterThan(10));
    });

    test('stops cleanly when the link drops', () async {
      final (client, store, _) = await setup(latency: const Duration(milliseconds: 5));
      final p = PidPoller(client, store)..subscribe('t', {0x0C: PollPriority.high});
      p.start();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await client.elm.transport.close();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(p.running, isFalse);
      expect(p.lastError, isNotNull);
    });

    test('single PID over TCP with a 30 ms adapter is at least 10 Hz', () async {
      // Realistic path: real TCP socket to the emulator server with latency.
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((client) {
        final emu = Elm327Emulator();
        final line = StringBuffer();
        client.listen((data) async {
          for (final c in String.fromCharCodes(data).split('')) {
            if (c == '\r') {
              final reply = emu.process(line.toString());
              line.clear();
              await Future<void>.delayed(const Duration(milliseconds: 30));
              client.add(reply.codeUnits);
            } else {
              line.write(c);
            }
          }
        });
      });
      final elm = Elm327(TcpTransport(host: '127.0.0.1', port: server.port));
      await elm.open();
      final client = ObdClient(elm, await elm.initialize());
      final store = DataStore();
      final p = PidPoller(client, store)..subscribe('t', {0x0C: PollPriority.high});
      p.start();
      await Future<void>.delayed(const Duration(seconds: 3));
      final hz = store[0x0C]!.rateHz(store.now, window: 2);
      final stats = p.stats;
      await p.stop();
      await elm.close();
      await server.close();
      // ignore: avoid_print
      print('TCP single PID: ${hz.toStringAsFixed(1)} Hz, '
          'RTT ${stats.averageRoundTrip.inMilliseconds} ms');
      expect(hz, greaterThanOrEqualTo(10));
    });
  });
}
