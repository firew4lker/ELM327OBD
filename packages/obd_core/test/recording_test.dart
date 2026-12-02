import 'dart:io';

import 'package:obd_core/obd_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('obdrec'));
  tearDown(() async => tmp.delete(recursive: true));

  test('CSV line format and quoting', () {
    expect(RecordingFormat.line(const RecSample(1.23456, 0x0C, 812.5)), '1.235,0C,Engine RPM,812.5,rpm');
    expect(RecordingFormat.line(const RecSample(2, 0x42, 14.0)), '2.000,42,Control module voltage,14,V');
    expect(RecordingFormat.splitCsv('1,"a, ""b""",3'), ['1', 'a, "b"', '3']);
  });

  test('writer + reader round trip, with metadata', () async {
    final store = DataStore();
    final file = File('${tmp.path}/sub/drive.csv');
    final w = await RecordingWriter.create(file, t0: 10, meta: {'vin': '1HGCM82633A004352', 'adapter': 'ELM327 v1.5'});
    store.listeners.add(w.add);
    store
      ..add(0x0C, 800, 10.5)
      ..add(0x0D, 0, 10.6)
      ..add(0x0C, 1500.25, 11.5);
    await w.close();
    expect(w.samples, 3);

    final rec = await RecordingFormat.load(file);
    expect(rec.meta['vin'], '1HGCM82633A004352');
    expect(rec.meta['adapter'], 'ELM327 v1.5');
    expect(rec.startedAt, isNotNull);
    expect(rec.samples.map((s) => s.pid), [0x0C, 0x0D, 0x0C]);
    expect(rec.samples.first.t, closeTo(0.5, 1e-9));
    expect(rec.samples.last.value, 1500.25);
    expect(rec.duration, closeTo(1.5, 1e-9));
    expect(rec.pids, {0x0C, 0x0D});
  });

  test('a log cut off mid-line (crash) still loads', () {
    const content = '${RecordingFormat.magic}\n'
        '# started: 2026-12-02T10:00:00.000\n'
        '${RecordingFormat.header}\n'
        '0.100,0C,Engine RPM,800,rpm\n'
        '0.200,0D,Vehicle speed,12,km/h\n'
        '0.300,0C,Engi';
    final rec = RecordingFormat.parse(content);
    expect(rec.samples, hasLength(2));
  });

  test('writer flushes to disk while recording', () async {
    final file = File('${tmp.path}/live.csv');
    final w = await RecordingWriter.create(file, t0: 0);
    w.add(0x0C, 0.1, 900);
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    expect(await file.readAsString(), contains('0.100,0C,Engine RPM,900,rpm'));
    await w.close();
  });

  test('player replays in time, seeks and restores the clock', () async {
    final rec = Recording(meta: const {}, samples: [
      for (var i = 0; i <= 20; i++) RecSample(i * 0.1, 0x0C, 1000.0 + i),
    ]);
    final store = DataStore();
    final p = RecordingPlayer(rec, store)..speed = 4;
    expect(store.now, 0);
    p.play();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(p.position, greaterThan(0.6));
    expect(store[0x0C]!.length, greaterThan(5));
    expect(store.now, p.position);

    p.seek(1.0);
    expect(store[0x0C]!.length, 11);
    expect(store[0x0C]!.latestValue, 1010);

    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(p.atEnd, isTrue);
    expect(p.playing, isFalse);

    p.dispose();
    expect(store.replaying, isFalse);
    expect(store[0x0C]!.isEmpty, isTrue);
  });
}
