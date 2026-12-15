import 'pomodoro_history.dart';

/// Use the same duration in the history UI and the copied summary. Restored
/// totals can contain seconds and milliseconds, or run well beyond 24 hours.
String focusDurationLabel(Duration value) {
  final minutes = value.inMinutes % 60;
  final seconds = value.inSeconds % 60;
  final ms = value.inMilliseconds % 1000;
  final parts = [
    if (value.inHours > 0) '${value.inHours} 小时',
    if (minutes > 0) '$minutes 分钟',
    if (ms > 0)
      '$seconds.${ms.toString().padLeft(3, '0')} 秒'
    else if (seconds > 0)
      '$seconds 秒',
  ];
  return parts.isEmpty ? '0 分钟' : parts.join(' ');
}

String _date(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

/// Only daily totals can enter clipboard text. The latest 48 details are not
/// a complete ledger and can refer to private or renamed tasks.
String? focusSummary(List<FocusDay> days, {required DateTime today}) {
  if (days.length != 1 && days.length != 7) return null;
  final start = focusDate(days.first.date);
  final end = focusDate(days.last.date);
  if (end.isAfter(focusDate(today))) return null;
  var count = 0;
  var duration = Duration.zero;
  for (var i = 0; i < days.length; i++) {
    final day = days[i];
    if (focusDate(day.date) != start.add(Duration(days: i))) return null;
    count += day.count;
    duration += day.duration;
  }
  if (count == 0 || duration <= Duration.zero) return null;
  final dates = start == end ? _date(start) : '${_date(start)} 至 ${_date(end)}';
  return '$dates｜已记录 $count 个专注阶段，合计 ${focusDurationLabel(duration)}。';
}
