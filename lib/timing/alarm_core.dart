// Adapted from tempo-app src/core/alarm.ts, MIT, Copyright (c) 2026 Fernando Halim.
// License: third_party/tempo/LICENSE.

enum AlarmRepeat { once, daily, weekdays }

class AlarmRule {
  final int hour, minute;
  final AlarmRepeat repeat;
  final Set<int> weekdays; // DateTime.weekday: Monday=1, Sunday=7.
  AlarmRule(
      {required this.hour,
      required this.minute,
      required this.repeat,
      Set<int> weekdays = const {}})
      : weekdays = Set.unmodifiable(weekdays);
  DateTime? nextOccurrence(DateTime from) =>
      _occurrence(from, backwards: false);

  // Search local calendar dates in either direction, not fixed 24-hour
  // intervals. The next occurrence is exclusive; recovery includes 'from'.
  DateTime? _occurrence(DateTime from, {required bool backwards}) {
    if (hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59 ||
        (repeat == AlarmRepeat.weekdays &&
            (weekdays.isEmpty || weekdays.any((day) => day < 1 || day > 7)))) {
      return null;
    }
    for (var offset = 0; offset <= 7; offset++) {
      final day = from.day + (backwards ? -offset : offset);
      final candidate = DateTime(from.year, from.month, day, hour, minute);
      if (backwards ? candidate.isAfter(from) : !candidate.isAfter(from)) {
        continue;
      }
      if (repeat == AlarmRepeat.weekdays &&
          !weekdays.contains(candidate.weekday)) continue;
      return candidate;
    }
    return null;
  }
}

class AlarmEntry {
  final String id, name;
  final AlarmRule rule;
  final bool enabled;
  final DateTime? nextFireAt;
  const AlarmEntry(
      {required this.id,
      required this.name,
      required this.rule,
      required this.enabled,
      required this.nextFireAt});
  AlarmEntry scheduled(DateTime now) => AlarmEntry(
      id: id,
      name: name,
      rule: rule,
      enabled: enabled,
      nextFireAt: enabled ? rule.nextOccurrence(now) : null);
  AlarmEntry withState(bool enabled, DateTime? next) => AlarmEntry(
      id: id, name: name, rule: rule, enabled: enabled, nextFireAt: next);
}

class AlarmSweep {
  final List<AlarmEntry> alarms, fired, missed;
  const AlarmSweep(this.alarms, this.fired, this.missed);
}

AlarmSweep sweepAlarms(List<AlarmEntry> alarms, DateTime now,
    {Duration grace = const Duration(minutes: 5)}) {
  final updated = <AlarmEntry>[],
      fired = <AlarmEntry>[],
      missed = <AlarmEntry>[];
  for (final alarm in alarms) {
    if (!alarm.enabled) {
      updated.add(alarm.withState(false, null));
      continue;
    }
    final scheduled = alarm.nextFireAt ?? alarm.rule.nextOccurrence(now);
    if (scheduled == null || scheduled.isAfter(now)) {
      updated.add(alarm.withState(true, scheduled));
      continue;
    }
    // After a sleep or a restart the stored date can be several cycles
    // behind. Never search before that date or replay a backlog: classify
    // each alarm once, using only the latest eligible occurrence.
    var due = scheduled;
    if (alarm.rule.repeat != AlarmRepeat.once && scheduled.isBefore(now)) {
      final recent = alarm.rule._occurrence(now, backwards: true);
      if (recent != null && recent.isAfter(scheduled)) due = recent;
    }
    if (now.difference(due) <= grace) {
      fired.add(due == scheduled ? alarm : alarm.withState(true, due));
    } else {
      missed.add(alarm);
    }
    if (alarm.rule.repeat == AlarmRepeat.once) {
      updated.add(alarm.withState(false, null));
    } else {
      updated.add(alarm.withState(true, alarm.rule.nextOccurrence(now)));
    }
  }
  if (fired.length > 1) {
    // List.sort is not stable. Preserve the settings order for equal times.
    final ordered = fired.indexed.toList()
      ..sort((a, b) {
        final byTime = a.$2.nextFireAt!.compareTo(b.$2.nextFireAt!);
        return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
      });
    fired.setAll(0, ordered.map((e) => e.$2));
  }
  return AlarmSweep(updated, fired, missed);
}
