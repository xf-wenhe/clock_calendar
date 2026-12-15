/// A civil date, not an instant. Constructing the key from local calendar
/// fields keeps weekly paging independent of DST and later time-zone changes.
DateTime focusDate(DateTime wallTime) =>
    DateTime.utc(wallTime.year, wallTime.month, wallTime.day);

class FocusDay {
  const FocusDay(this.date, {this.count = 0, this.duration = Duration.zero});

  final DateTime date;
  final int count;
  final Duration duration;
}

class FocusEntry {
  const FocusEntry(this.date, this.minute, this.duration, this.taskId);

  final DateTime date;
  final int minute;
  final Duration duration;
  final String? taskId;

  String get timeLabel =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
}

/// Only completed work phases are eligible. Daily totals are independent of
/// the limited detail list. No task titles or wall-clock timer deadlines here.
class PomodoroHistory {
  static const dayLimit = 28;
  static const detailLimit = 48;
  static const defaultGoal = 4;
  static const maxGoal = 24;
  static const _dayMs = Duration.millisecondsPerDay;

  final Map<DateTime, FocusDay> _days = {};
  final List<FocusEntry> _recent = [];
  int _goal = defaultGoal;
  bool _enabled = true;

  int get goal => _goal;
  bool get enabled => _enabled;
  bool get hasData => _days.isNotEmpty;

  /// Keep IDs of removed tasks reserved while their details remain on disk.
  bool referencesTask(String id) => _recent.any((entry) => entry.taskId == id);

  FocusDay on(DateTime date) {
    final key = focusDate(date);
    return _days[key] ?? FocusDay(key);
  }

  List<FocusEntry> entries(DateTime date) {
    final key = focusDate(date);
    return _recent.reversed
        .where((entry) => entry.date == key)
        .toList(growable: false);
  }

  void setPreferences({required int goal, required bool enabled}) {
    if (goal < 1 || goal > maxGoal) {
      throw RangeError.range(goal, 1, maxGoal, 'goal');
    }
    _goal = goal;
    _enabled = enabled;
  }

  void clear() {
    _days.clear();
    _recent.clear();
  }

  void trim(DateTime today) {
    final oldest =
        focusDate(today).subtract(const Duration(days: dayLimit - 1));
    _days.removeWhere((day, _) => day.isBefore(oldest));
    // Also bound storage if the wall clock jumps backwards repeatedly.
    while (_days.length > dayLimit) {
      _days.remove(_days.keys.first);
    }
    _recent.removeWhere((entry) => !_days.containsKey(entry.date));
  }

  void complete(DateTime end, Duration length, String? taskId) {
    if (!_enabled) return;
    final date = focusDate(end);
    final prior = on(date);
    _days[date] = FocusDay(date,
        count: prior.count + 1, duration: prior.duration + length);
    _recent.add(FocusEntry(date, end.hour * 60 + end.minute, length,
        taskId != null && taskId.length <= 128 ? taskId : null));
    if (_recent.length > detailLimit) _recent.removeAt(0);
    if (_days.length > dayLimit) trim(date);
  }

  static int _key(DateTime date) =>
      date.year * 10000 + date.month * 100 + date.day;

  static DateTime? _decodeDate(Object? value) {
    if (value is! int || value < 10101 || value > 99991231) return null;
    final date =
        DateTime.utc(value ~/ 10000, (value ~/ 100) % 100, value % 100);
    return _key(date) == value ? date : null;
  }

  Map<String, Object?> encode() => {
        'goal': _goal,
        'enabled': _enabled,
        'days': [
          for (final d in _days.values)
            {
              'date': _key(d.date),
              'count': d.count,
              'ms': d.duration.inMilliseconds
            },
        ],
        'recent': [
          for (final e in _recent)
            {
              'date': _key(e.date),
              'minute': e.minute,
              'ms': e.duration.inMilliseconds,
              if (e.taskId != null) 'task': e.taskId
            },
        ],
      };

  /// A bad optional history must not block legacy timer/task recovery.
  /// Accept only valid, unique civil dates and details backed by their totals.
  static PomodoroHistory decode(Object? raw,
      {required int totalCompleted, required DateTime today}) {
    final history = PomodoroHistory();
    if (raw is! Map) return history;
    final goal = raw['goal'];
    if (goal is int && goal >= 1 && goal <= maxGoal) history._goal = goal;
    history._enabled = raw['enabled'] != false;
    final days = raw['days'];
    if (days is! List || days.length > dayLimit) return history;
    var left = totalCompleted;
    for (final record in days) {
      if (record is! Map) continue;
      final day = _decodeDate(record['date']);
      final count = record['count'], ms = record['ms'];
      if (day == null ||
          history._days.containsKey(day) ||
          count is! int ||
          count < 1 ||
          count > left ||
          count > 100000 ||
          ms is! int ||
          ms < count ||
          ms > count * _dayMs) {
        continue;
      }
      left -= count;
      history._days[day] =
          FocusDay(day, count: count, duration: Duration(milliseconds: ms));
    }
    final details = raw['recent'];
    if (details is List && details.length <= detailLimit) {
      final room = Map<DateTime, FocusDay>.of(history._days);
      for (final record in details) {
        if (record is! Map) continue;
        final day = _decodeDate(record['date']);
        final remaining = room[day];
        final minute = record['minute'], ms = record['ms'], id = record['task'];
        if (day == null ||
            remaining == null ||
            remaining.count <= 0 ||
            minute is! int ||
            minute < 0 ||
            minute >= 1440 ||
            ms is! int ||
            ms < 1 ||
            ms > _dayMs ||
            (id != null && (id is! String || id.isEmpty || id.length > 128))) {
          continue;
        }
        final duration = Duration(milliseconds: ms);
        final balance = remaining.duration - duration;
        final count = remaining.count - 1;
        if (balance.inMilliseconds < count ||
            balance.inMilliseconds > count * _dayMs) {
          continue;
        }
        room[day] = FocusDay(day, count: count, duration: balance);
        history._recent.add(FocusEntry(day, minute, duration, id as String?));
      }
    }
    history.trim(today);
    return history;
  }
}
