import 'dart:convert';

import 'package:clock_calendar_app/timing/alarm_controller.dart';
import 'package:clock_calendar_app/timing/alarm_core.dart';
import 'package:flutter_test/flutter_test.dart';

// 14 December 2026 is a Monday. Construct local civil dates, not 24h offsets.
DateTime _at(int day, [int minute = 30]) => DateTime(2026, 12, day, 7, minute);

AlarmEntry _alarm(String id, DateTime due,
        {AlarmRepeat repeat = AlarmRepeat.daily,
        Set<int> days = const {},
        bool enabled = true}) =>
    AlarmEntry(
        id: id,
        name: id,
        rule: AlarmRule(
            hour: due.hour, minute: due.minute, repeat: repeat, weekdays: days),
        enabled: enabled,
        nextFireAt: due);

Map<String, dynamic> _json(List<AlarmEntry> entries) => {
      'alarms': [
        for (final alarm in entries)
          {
            'id': alarm.id,
            'name': alarm.name,
            'hour': alarm.rule.hour,
            'minute': alarm.rule.minute,
            'weekdays': alarm.rule.weekdays.toList(),
            'repeat': alarm.rule.repeat.name,
            'enabled': alarm.enabled,
            'nextFireAt': alarm.nextFireAt?.toIso8601String(),
          }
      ],
      'snoozes': [],
    };

void main() {
  const us = Duration(microseconds: 1);
  const grace = Duration(minutes: 5);

  test('跨日停摆：恢复时间早 1 微秒、正点、边界及超时，均只归类一次', () {
    final alarm = _alarm('daily', _at(14));
    for (final (now, rings, next) in [
      (_at(15).subtract(us), false, _at(15)),
      (_at(15), true, _at(16)),
      (_at(15, 31), true, _at(16)),
      (_at(15).add(grace), true, _at(16)),
      (_at(15).add(grace + us), false, _at(16)),
    ]) {
      final r = sweepAlarms([alarm], now);
      expect(r.fired.map((a) => a.nextFireAt), [if (rings) _at(15)],
          reason: '$now');
      expect(r.missed.map((a) => a.id), [if (!rings) 'daily']);
      expect(r.alarms.single.nextFireAt, next);
      expect(sweepAlarms(r.alarms, now).fired, isEmpty);
    }
  });

  test('交替星期与单次混合：按实际发生时间入队，同刻保序，设置列表不重排', () {
    final alarms = [
      _alarm('last', _at(14, 32),
          repeat: AlarmRepeat.weekdays, days: {1, 3, 5}),
      _alarm('same1', _at(15)),
      _alarm('expired', _at(14), repeat: AlarmRepeat.once),
      _alarm('same2', _at(14)),
      _alarm('first', _at(16, 29), repeat: AlarmRepeat.once),
      _alarm('off', _at(14), enabled: false),
      _alarm('monday', _at(14), repeat: AlarmRepeat.weekdays, days: {1}),
    ];
    final r = sweepAlarms(alarms, _at(16, 33));
    expect(r.alarms.map((a) => a.id), alarms.map((a) => a.id));
    expect(r.fired.map((a) => a.id), ['first', 'same1', 'same2', 'last']);
    expect(r.fired.map((a) => a.nextFireAt),
        [_at(16, 29), _at(16), _at(16), _at(16, 32)]);
    expect(r.missed.map((a) => a.id), ['expired', 'monday']);
    expect(r.alarms.map((a) => a.nextFireAt),
        [_at(18, 32), _at(17), null, _at(17), null, null, _at(21)]);
    expect(r.alarms.where((a) => !a.enabled).map((a) => a.id),
        ['expired', 'first', 'off']);
  });

  test('重开旧 JSON：跨周日午夜宽限期只补一次，回拨与再次恢复不重响', () {
    DateTime sunday(int day) => DateTime(2026, 12, day, 23, 58);
    final alarm =
        _alarm('weekly', sunday(13), repeat: AlarmRepeat.weekdays, days: {7});
    var now = DateTime(2026, 12, 21, 0, 3);
    var rings = 0;
    final writes = <Map<String, Object>>[];
    AlarmController restore(Map<String, dynamic> data) {
      final c = AlarmController(
          now: () => now,
          autoTick: false,
          onRing: () => rings++,
          onChanged: writes.add);
      addTearDown(c.dispose);
      c.restore(jsonDecode(jsonEncode(data)) as Map<String, dynamic>);
      return c;
    }

    final first = restore(_json([alarm]));
    expect(first.queue.single.id, 'weekly');
    expect(first.alarms.single.nextFireAt, sunday(27));
    expect(first.recoveryCount, 0);
    expect(writes, hasLength(1));
    expect(rings, 1);
    first.stop();
    writes.clear();
    now = sunday(20).subtract(us);
    final again = restore(first.snapshot());
    now = sunday(20);
    again.check();
    now = DateTime(2026, 12, 21, 0, 3);
    again.check();
    expect(again.queue, isEmpty);
    expect(writes, isEmpty);
    expect(rings, 1);
    now = sunday(27);
    again.check();
    expect(again.queue.single.id, 'weekly');
    expect(rings, 2);
  });

  testWidgets('后台每秒轮询遇前拨：多天只补当前一轮，贪睡到期不受影响', (tester) async {
    var now = _at(14, 29);
    var signals = 0, writes = 0;
    final c = AlarmController(
        now: () => now, onRing: () => signals++, onChanged: (_) => writes++);
    try {
      final saved = _json([
        _alarm('daily', _at(14)),
        _alarm('once', _at(14), repeat: AlarmRepeat.once),
      ]);
      c.restore(saved);
      await tester.pump(const Duration(seconds: 1));
      expect(writes, 0);
      now = _at(44, 31);
      await tester.pump(const Duration(seconds: 1));
      expect(c.queue.map((a) => a.id), ['daily']);
      expect(signals, 1);
      expect(writes, 1);
      expect(c.alarms.first.nextFireAt, _at(45));
      expect(c.alarms.last.enabled, isFalse);
      await tester.pump(const Duration(seconds: 3));
      expect(signals, 1);
      expect(writes, 1);
      c.snooze();
      now = _at(44, 40);
      await tester.pump(const Duration(seconds: 1));
      expect(c.queue.single.id, 'daily');
      expect(signals, 2);
    } finally {
      c.dispose();
    }
  });

  test('不同宽限期和未来计划：不提前、不过度补响、不放宽精确边界', () {
    final alarm = _alarm('daily', _at(14));
    final other = _alarm('future', _at(17));
    final r = sweepAlarms([alarm, other], _at(16, 31),
        grace: const Duration(minutes: 1));
    expect(r.fired.single.nextFireAt, _at(16));
    expect(r.missed, isEmpty);
    expect(r.alarms.last.nextFireAt, _at(17));
    final late = sweepAlarms([alarm], _at(16, 31).add(us),
        grace: const Duration(minutes: 1));
    expect(late.fired, isEmpty);
    expect(late.missed.single.id, 'daily');
    expect(
        sweepAlarms([alarm], _at(16), grace: Duration.zero)
            .fired
            .single
            .nextFireAt,
        _at(16));
  });

  test('跨月和时区季节边界用同一本地日历规则，不假设每天恰好 24 小时', () {
    for (final (month, day) in [(3, 8), (11, 1), (12, 31)]) {
      final old = DateTime(2026, month, day - 3, 2, 30);
      final alarm = _alarm('daily', old);
      final now = DateTime(2026, month, day, 2, 30);
      final r = sweepAlarms([alarm], now);
      expect(r.fired.single.nextFireAt, now);
      expect(r.alarms.single.nextFireAt, DateTime(2026, month, day + 1, 2, 30));
    }
  });

  test('127 组指定星期 × 22 天跨度 × 6 个边界时刻，与逐日枚举基准一致', () {
    var checked = 0;
    DateTime due(int day) => DateTime(2026, 12, day, 23, 58);
    for (var mask = 1; mask <= 127; mask++) {
      final days = {
        for (var d = 1; d <= 7; d++)
          if (mask & (1 << (d - 1)) != 0) d
      };
      final first = 13 + days.first;
      final alarm =
          _alarm('week', due(first), repeat: AlarmRepeat.weekdays, days: days);
      for (var day = first; day <= first + 21; day++) {
        for (final offset in [
          -us,
          Duration.zero,
          us,
          grace - us,
          grace,
          grace + us
        ]) {
          final now = due(day).add(offset);
          DateTime? ring, next;
          for (var step = first; step <= day + 7; step++) {
            final t = due(step);
            if (!days.contains(t.weekday)) continue;
            if (t.isAfter(now)) {
              next = t;
              break;
            }
            if (now.difference(t) <= grace) ring = t;
          }
          final r = sweepAlarms([alarm], now);
          final missed = ring == null && !now.isBefore(due(first));
          if (r.fired.length != (ring == null ? 0 : 1) ||
              r.fired.firstOrNull?.nextFireAt != ring ||
              r.missed.length != (missed ? 1 : 0) ||
              r.alarms.single.nextFireAt != next) {
            fail('days=$days now=$now expected ring=$ring next=$next '
                'actual ring=${r.fired.map((a) => a.nextFireAt)} '
                'missed=${r.missed.length} next=${r.alarms.single.nextFireAt}');
          }
          checked++;
        }
      }
    }
    expect(checked, 16764);
  });
}
