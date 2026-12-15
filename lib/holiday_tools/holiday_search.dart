import 'dart:convert';

import '../date_tools/civil_date.dart';
import '../services/holiday_data.dart';

/// Only packaged marks: no profile directory, update check or calendar cache.
/// Civil dates are carried as UTC year/month/day fields, never as instants.
class HolidaySearch {
  const HolidaySearch._(this.from, this.through, this.rest, this.work,
      this.firstGap, this.openEnd);

  final DateTime from;
  final DateTime through;
  final List<HolidayDay> rest;
  final HolidayDay? work;

  /// The first unmarked date without a year file. No result may cross it.
  final DateTime? firstGap;

  /// The last marked day was followed by unknown data or the scan limit.
  final bool openEnd;

  static Future<HolidaySearch> load(
      DateTime date, Future<String> Function(int year) readBundleYear) async {
    final from = CivilDate.day(date);
    if (!CivilDate.allowed(from)) {
      return HolidaySearch._(from, from, const [], null, from, false);
    }
    final endYear =
        from.year == CivilDate.last.year ? from.year : from.year + 1;
    final through = DateTime.utc(endYear, 12, 31);
    final data = HolidayData();
    // Each file can include dates from either neighboring year. A malformed
    // or mislabelled file must not make some other year's coverage look valid.
    for (var year = from.year - 1; year <= endYear + 1; year++) {
      if (year < CivilDate.first.year || year > CivilDate.last.year) continue;
      try {
        final body = await readBundleYear(year);
        final header = jsonDecode(body);
        if (header is Map && header['year'] == year) data.addJson(body);
      } catch (_) {
        // A missing bundle asset may be a FlutterError, not just an Exception.
      }
    }

    final rest = <HolidayDay>[];
    HolidayDay? work;
    DateTime? gap;
    var extending = false;
    for (var day = from;
        !day.isAfter(through);
        day = day.add(const Duration(days: 1))) {
      final mark = data.lookup(day);
      // An explicit cross-year row counts for that day, not its entire year.
      if (mark == null && !data.hasYear(day.year)) {
        gap = day;
        break;
      }
      if (mark != null && mark.isOffDay && (rest.isEmpty || extending)) {
        rest.add(HolidayDay(day, mark.name.trim(), true));
        extending = true;
      } else {
        extending = false;
        if (mark != null && !mark.isOffDay) {
          work ??= HolidayDay(day, mark.name.trim(), false);
        }
      }
      if (rest.isNotEmpty && !extending && work != null) break;
    }
    return HolidaySearch._(
        from, through, List.unmodifiable(rest), work, gap, extending);
  }
}
