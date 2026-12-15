import 'dart:async';
import 'package:flutter/foundation.dart';
import 'alarm_core.dart';

class AlarmRing {
  final String id, name;
  const AlarmRing(this.id, this.name);
}

class _Snooze {
  final AlarmRing ring;
  final DateTime due;
  const _Snooze(this.ring, this.due);
}

class AlarmController extends ChangeNotifier {
  AlarmController(
      {DateTime Function()? now,
      this.onRing,
      this.onChanged,
      bool autoTick = true})
      : _now = now ?? DateTime.now {
    if (autoTick) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => check());
    }
  }
  final DateTime Function() _now;
  final VoidCallback? onRing;
  final void Function(Map<String, Object>)? onChanged;
  Timer? _timer;
  List<AlarmEntry> _alarms = [];
  final List<AlarmRing> _queue = [];
  List<_Snooze> _snoozes = [];
  // Invalid legacy records are never scheduled. Keeping them separately means
  // the next ordinary save cannot silently drop the original values.
  final List<Object?> _recovery = [];
  bool _activeRingCancelled = false;
  int _counter = 0;
  int get recoveryCount => _recovery.length;
  DateTime get referenceTime => _now();

  DateTime? snoozeDueFor(String id) {
    DateTime? next;
    for (final snooze in _snoozes) {
      if (snooze.ring.id == id && (next == null || snooze.due.isBefore(next))) {
        next = snooze.due;
      }
    }
    return next;
  }

  void cancelSnooze(String id) {
    final count = _snoozes.length;
    _snoozes.removeWhere((s) => s.ring.id == id);
    if (_snoozes.length != count) _changed();
  }

  void _cancelPending(String id) {
    _snoozes.removeWhere((s) => s.ring.id == id);
    // The first reminder already owns the open dialog. Its eventual response
    // must not dismiss or snooze the next unrelated alarm in the queue.
    if (_queue.isNotEmpty && _queue.first.id == id) {
      _activeRingCancelled = true;
    }
    for (var i = _queue.length - 1; i > 0; i--) {
      if (_queue[i].id == id) _queue.removeAt(i);
    }
  }

  List<AlarmEntry> get alarms => List.unmodifiable(_alarms);
  List<AlarmRing> get queue => List.unmodifiable(_queue);
  void _changed() {
    notifyListeners();
    onChanged?.call(snapshot());
  }

  void add(String name, AlarmRule rule) {
    final next = rule.nextOccurrence(_now());
    if (next == null) throw ArgumentError('闹钟时间或星期无效');
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_counter++}';
    _alarms.add(AlarmEntry(
        id: id,
        name: name.trim().isEmpty ? '闹钟' : name.trim(),
        rule: rule,
        enabled: true,
        nextFireAt: next));
    _changed();
  }

  void update(String id, String name, AlarmRule rule) {
    final next = rule.nextOccurrence(_now());
    if (next == null) throw ArgumentError('闹钟时间或星期无效');
    final index = _alarms.indexWhere((a) => a.id == id);
    if (index < 0) return;
    final old = _alarms[index];
    final changedRule = old.rule.hour != rule.hour ||
        old.rule.minute != rule.minute ||
        old.rule.repeat != rule.repeat ||
        (rule.repeat == AlarmRepeat.weekdays &&
            !setEquals(old.rule.weekdays, rule.weekdays));
    final label = name.trim().isEmpty ? '闹钟' : name.trim();
    if (changedRule) {
      _cancelPending(id);
    } else if (label != old.name) {
      final renamed = AlarmRing(id, label);
      for (var i = 0; i < _snoozes.length; i++) {
        if (_snoozes[i].ring.id == id) {
          _snoozes[i] = _Snooze(renamed, _snoozes[i].due);
        }
      }
      for (var i = 0; i < _queue.length; i++) {
        if (_queue[i].id == id) _queue[i] = renamed;
      }
    }
    _alarms[index] = AlarmEntry(
        id: id,
        name: label,
        rule: rule,
        enabled: old.enabled,
        nextFireAt: !old.enabled
            ? null
            : changedRule
                ? next
                : old.nextFireAt ?? next);
    _changed();
  }

  void setEnabled(String id, bool enabled) {
    _alarms = [
      for (final a in _alarms)
        if (a.id == id)
          a.withState(enabled, enabled ? a.rule.nextOccurrence(_now()) : null)
        else
          a
    ];
    if (!enabled) _cancelPending(id);
    _changed();
  }

  void delete(String id) {
    _alarms.removeWhere((a) => a.id == id);
    _cancelPending(id);
    _changed();
  }

  void check() {
    final now = _now();
    final wasEmpty = _queue.isEmpty;
    final result = sweepAlarms(_alarms, now);
    var modified = result.fired.isNotEmpty || result.missed.isNotEmpty;
    _alarms = result.alarms;
    for (final a in result.fired) {
      _queue.add(AlarmRing(a.id, a.name));
    }
    final remaining = <_Snooze>[];
    for (final s in _snoozes) {
      if (s.due.isAfter(now)) {
        remaining.add(s);
        continue;
      }
      modified = true;
      if (now.difference(s.due) <= const Duration(minutes: 5)) {
        _queue.add(s.ring);
      }
    }
    _snoozes = remaining;
    if (modified) _changed();
    if (wasEmpty && _queue.isNotEmpty) onRing?.call();
  }

  void stop() {
    if (_queue.isEmpty) return;
    _queue.removeAt(0);
    _activeRingCancelled = false;
    _changed();
  }

  void snooze({Duration duration = const Duration(minutes: 9)}) {
    if (_queue.isEmpty) return;
    final ring = _queue.removeAt(0);
    if (!_activeRingCancelled) {
      _snoozes.add(_Snooze(ring, _now().add(duration)));
    }
    _activeRingCancelled = false;
    _changed();
  }

  Map<String, Object> snapshot() => {
        if (_recovery.isNotEmpty) 'recovery': List<Object?>.of(_recovery),
        'alarms': [
          for (final a in _alarms)
            {
              'id': a.id,
              'name': a.name,
              'hour': a.rule.hour,
              'minute': a.rule.minute,
              'repeat': a.rule.repeat.name,
              'weekdays': a.rule.weekdays.toList(),
              'enabled': a.enabled,
              'nextFireAt': a.nextFireAt?.toIso8601String()
            }
        ],
        'snoozes': [
          for (final s in _snoozes)
            {
              'id': s.ring.id,
              'name': s.ring.name,
              'due': s.due.toIso8601String()
            }
        ],
      };

  // DateTime.tryParse accepts overflowing values such as 2026-02-31 and
  // 25:90, silently scheduling a different day. Only accept valid saved
  // timestamps; preserve the original row if it needs manual recovery.
  static final _timestamp = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:[.,]\d+)?)?(?:[zZ]|[+-](?:[01]\d|2[0-3]):?[0-5]\d)?$',
  );

  static DateTime? _savedTime(Object? value) {
    if (value is! String) return null;
    final match = _timestamp.firstMatch(value);
    if (match == null) return null;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    if (month < 1 ||
        month > 12 ||
        day < 1 ||
        day > DateTime.utc(year, month + 1, 0).day ||
        int.parse(match[4]!) > 23 ||
        int.parse(match[5]!) > 59 ||
        int.parse(match[6] ?? '0') > 59) return null;
    return DateTime.tryParse(value);
  }

  static AlarmEntry? _parseAlarm(Object? row, DateTime now) {
    if (row is! Map ||
        row['id'] is! String ||
        (row['id'] as String).trim().isEmpty ||
        row['name'] is! String ||
        row['hour'] is! int ||
        row['minute'] is! int ||
        row['enabled'] is! bool ||
        row['weekdays'] is! List) return null;
    final repeat = AlarmRepeat.values
        .where((value) => value.name == row['repeat'])
        .firstOrNull;
    final days = row['weekdays'] as List;
    if (repeat == null ||
        days.any((day) => day is! int || day < 1 || day > 7)) {
      return null;
    }
    final rule = AlarmRule(
        hour: row['hour'],
        minute: row['minute'],
        repeat: repeat,
        weekdays: days.cast<int>().toSet());
    if (rule.nextOccurrence(now) == null) return null;
    final rawNext = row['nextFireAt'];
    final next = _savedTime(rawNext);
    if (rawNext != null && next == null) return null;
    return AlarmEntry(
        id: row['id'],
        name: row['name'],
        rule: rule,
        enabled: row['enabled'],
        nextFireAt: next);
  }

  void restore(Map<String, dynamic> data) {
    final rows = data['alarms'];
    final snoozes = data['snoozes'];
    final valid = <String, AlarmEntry>{};
    final delayed = <_Snooze>[];
    final snoozeKeys = <(String, int)>{};
    final recovery = <Object?>[
      if (data['recovery'] is List) ...data['recovery'] as List,
    ];
    final now = _now();
    // Never reserve an ID until every field has passed validation.
    if (rows is List) {
      for (final row in rows) {
        final alarm = _parseAlarm(row, now);
        if (alarm == null || valid.containsKey(alarm.id)) {
          recovery.add({'alarm': row});
        } else {
          valid[alarm.id] = alarm;
        }
      }
    } else {
      recovery.add({'alarms': rows});
    }
    if (snoozes is List) {
      for (final row in snoozes) {
        final alarm = row is Map ? valid[row['id']] : null;
        final due = row is Map ? _savedTime(row['due']) : null;
        if (alarm == null ||
            due == null ||
            (!alarm.enabled && alarm.rule.repeat != AlarmRepeat.once) ||
            !snoozeKeys.add((alarm.id, due.microsecondsSinceEpoch))) {
          recovery.add({'snooze': row});
          continue;
        }
        // A one-off alarm is disabled by firing but its snooze remains valid.
        delayed.add(_Snooze(AlarmRing(alarm.id, alarm.name), due));
      }
    } else if (snoozes != null) {
      recovery.add({'snoozes': snoozes});
    }
    _recovery
      ..clear()
      ..addAll(recovery);
    _alarms = valid.values.toList();
    _snoozes = delayed;
    notifyListeners();
    // This persists only if an actual alarm was due or beyond the grace period.
    check();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
