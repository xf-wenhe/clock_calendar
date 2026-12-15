/// Civil arithmetic uses the entered year/month/day only, never an elapsed
/// duration between two local midnights. The UTC values here are date
/// containers, not instants to convert back to the host's time zone.
abstract final class CivilDate {
  static final first = DateTime.utc(1900);
  static final last = DateTime.utc(2100, 12, 31);
  static final _date = RegExp(
    r'^([0-9]{4})([-./])([0-9]{1,2})\2([0-9]{1,2})$',
  );
  static final _chinese = RegExp(
    r'^([0-9]{4})\s*年\s*([0-9]{1,2})\s*月\s*([0-9]{1,2})\s*日?$',
  );
  static final _compact = RegExp(r'^([0-9]{4})([0-9]{2})([0-9]{2})$');
  static final _signed = RegExp(r'^[+-]?[0-9]+$');
  static const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  static DateTime day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  static bool allowed(DateTime date) => date.year >= 1900 && date.year <= 2100;

  static String weekday(DateTime date) => _weekdays[date.weekday - 1];

  static String format(DateTime date) {
    String pair(int value) => value.toString().padLeft(2, '0');
    return '${date.year}-${pair(date.month)}-${pair(date.day)}';
  }

  // Normalize full-width digits and common IME signs without rewriting a
  // TextEditingController or disturbing its active composing range.
  static String _clean(String input) => input
      .trim()
      .replaceAllMapped(RegExp('[０-９]'),
          (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xff10 + 0x30))
      .replaceAll('＋', '+')
      .replaceAll('－', '-')
      .replaceAll('−', '-')
      .replaceAll('／', '/');

  static DateTime? parse(String input) {
    if (input.length > 64) return null;
    final text = _clean(input);
    final match = _date.firstMatch(text) ??
        _chinese.firstMatch(text) ??
        _compact.firstMatch(text);
    if (match == null) return null;
    final year = int.parse(match[1]!);
    final month = int.parse(match[match.groupCount - 1]!);
    final day = int.parse(match[match.groupCount]!);
    final date = DateTime.utc(year, month, day);
    if (!allowed(date) || date.month != month || date.day != day) return null;
    return date;
  }

  static int? parseDays(String input) {
    if (input.length > 24) return null;
    final text = _clean(input);
    return _signed.hasMatch(text) ? int.tryParse(text, radix: 10) : null;
  }

  static DateTime? shift(DateTime start, int amount) {
    if (!allowed(start)) return null;
    final origin = day(start);
    // Validate before constructing Duration: a huge signed input must not
    // overflow to a plausible-looking result.
    if (amount < first.difference(origin).inDays ||
        amount > last.difference(origin).inDays) {
      return null;
    }
    return origin.add(Duration(days: amount));
  }
}

class CivilSpan {
  CivilSpan(DateTime start, DateTime target)
      : start = CivilDate.day(start),
        target = CivilDate.day(target);

  final DateTime start;
  final DateTime target;

  int get signedDays => target.difference(start).inDays;
  int get days => signedDays.abs();

  /// Count (earlier, later] in either direction. This is not a national
  /// holiday or transferred-workday calendar. At most six days are scanned.
  int get weekdays {
    final earlier = signedDays < 0 ? target : start;
    final length = days;
    var count = length ~/ 7 * 5;
    for (var i = 0; i < length % 7; i++) {
      if ((earlier.weekday + i) % 7 < 5) count++;
    }
    return count;
  }

  int get weekendDays => days - weekdays;
}
