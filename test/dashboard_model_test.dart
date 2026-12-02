import 'dart:convert';

import 'package:elm327obd/state/dashboard_model.dart';
import 'package:elm327obd/ui/dashboard/chart_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obd_core/obd_core.dart';

void main() {
  test('layouts survive a JSON round trip', () {
    final presets = presetLayouts();
    final json = jsonEncode([for (final l in presets) l.toJson()]);
    final back = [
      for (final e in jsonDecode(json) as List) DashboardLayout.fromJson((e as Map).cast<String, Object?>()),
    ];
    expect(back.map((l) => l.name), presets.map((l) => l.name));
    expect(jsonEncode([for (final l in back) l.toJson()]), json);
    expect(back.first.slots, hasLength(maxSlots));
    expect(back.first.slots[2]!.series.first.warnAbove, 105);
  });

  test('colors stay with their PID when another series is removed', () {
    final c = ChartConfig();
    for (final pid in [0x0C, 0x0D, 0x05]) {
      c.series.add(SeriesConfig(pid: pid, colorSlot: c.nextColorSlot()));
    }
    expect(c.series.map((s) => s.colorSlot), [0, 1, 2]);
    c.series.removeAt(0);
    expect(c.series.map((s) => s.colorSlot), [1, 2]);
    c.series.add(SeriesConfig(pid: 0x11, colorSlot: c.nextColorSlot()));
    expect(c.series.last.colorSlot, 0); // reuses the freed slot
  });

  test('layout PIDs: visible slots only, highest priority wins', () {
    final l = DashboardLayout(name: 't', columns: 1, rows: 2, slots: [
      ChartConfig(series: [SeriesConfig(pid: 0x0C, colorSlot: 0, priority: PollPriority.low)]),
      ChartConfig(series: [SeriesConfig(pid: 0x0C, colorSlot: 0, priority: PollPriority.high)]),
      ChartConfig(series: [SeriesConfig(pid: 0x0D, colorSlot: 0)]), // hidden slot
    ]);
    expect(l.pids, {0x0C: PollPriority.high});
  });

  test('nice ticks', () {
    final t = niceTicks(13.2, 87.9, target: 4);
    expect(t.step, 20);
    expect(t.ticks, [0, 20, 40, 60, 80, 100]);
    expect(formatTick(0.25, 0.05), '0.25');
  });

  test('valueAt returns the last sample at or before t', () {
    final s = PidSeries(0x0C, capacity: 10)
      ..add(1, 10)
      ..add(2, 20)
      ..add(3, 30);
    expect(valueAt(s, 2.5), 20);
    expect(valueAt(s, 2), 20);
    expect(valueAt(s, 0.5), isNull);
    expect(valueAt(s, 30), isNull); // too old
  });

  test('alarm thresholds', () {
    final s = SeriesConfig(pid: 0x05, colorSlot: 0, warnAbove: 105, warnBelow: 0);
    expect(s.isAlarm(110), isTrue);
    expect(s.isAlarm(-5), isTrue);
    expect(s.isAlarm(90), isFalse);
  });
}
