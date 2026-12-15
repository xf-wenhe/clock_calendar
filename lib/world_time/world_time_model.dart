import 'dart:async';

import 'package:flutter/services.dart';

class WorldCity {
  const WorldCity(this.name, this.zone, this.aliases);
  final String name;
  final String zone;
  final String aliases;

  bool matches(String query) {
    final normalized =
        query.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (normalized.isEmpty || name.contains(normalized)) return true;
    final words = aliases.split(' ');
    if (normalized == 'us' || normalized == 'uk') {
      return words.contains(normalized);
    }
    return words.any((alias) => alias.contains(normalized));
  }
}

const worldCities = <WorldCity>[
  WorldCity(
      '北京', 'China Standard Time', '上海 深圳 中国 beijing shanghai shenzhen china'),
  WorldCity('东京', 'Tokyo Standard Time', '日本 tokyo dongjing japan'),
  WorldCity('新加坡', 'Singapore Standard Time', 'singapore xinjiapo'),
  WorldCity(
      '新德里', 'India Standard Time', '印度 孟买 newdelhi india mumbai xindeli'),
  WorldCity('加德满都', 'Nepal Standard Time', '尼泊尔 kathmandu nepal jiademandu'),
  WorldCity('迪拜', 'Arabian Standard Time', '阿联酋 dubai dibai'),
  WorldCity('伦敦', 'GMT Standard Time', '英国 london lundun uk'),
  WorldCity('巴黎', 'Romance Standard Time', '法国 paris bali france'),
  WorldCity('柏林', 'W. Europe Standard Time', '德国 berlin bolin germany'),
  WorldCity('约翰内斯堡', 'South Africa Standard Time',
      '南非 johannesburg southafrica yuehanneisibao'),
  WorldCity('纽约', 'Eastern Standard Time', '美国 东部 newyork niuyue nyc us'),
  WorldCity('芝加哥', 'Central Standard Time', '美国 中部 chicago zhijiage us'),
  WorldCity('洛杉矶', 'Pacific Standard Time',
      '美国 西部 旧金山 西雅图 losangeles luoshanji sanfrancisco seattle us'),
  WorldCity('圣保罗', 'E. South America Standard Time',
      '巴西 saopaulo sãopaulo brazil shengbaoluo'),
  WorldCity('悉尼', 'AUS Eastern Standard Time', '澳大利亚 澳洲 sydney xini australia'),
  WorldCity(
      '奥克兰', 'New Zealand Standard Time', '新西兰 auckland newzealand aokelan'),
];

/// UTC calendar fields used as civil components only: never re-interpret them
/// using the computer's time zone (including repeated/skipped local hours).
class CityReading {
  CityReading(DateTime instant, this.offsetMinutes)
      : wall = instant.toUtc().add(Duration(minutes: offsetMinutes));

  final DateTime wall;
  final int offsetMinutes;

  static String _two(int value) => value.toString().padLeft(2, '0');
  static const _days = ['一', '二', '三', '四', '五', '六', '日'];
  String get clock => '${_two(wall.hour)}:${_two(wall.minute)}';
  String get day => '${wall.month}月${wall.day}日 周${_days[wall.weekday - 1]}';
  String get date => '${wall.year}-${_two(wall.month)}-${_two(wall.day)}';
  String get offset {
    final magnitude = offsetMinutes.abs();
    return 'UTC${offsetMinutes < 0 ? '-' : '+'}${_two(magnitude ~/ 60)}:${_two(magnitude % 60)}';
  }

  DateTime get _civilDay => DateTime.utc(wall.year, wall.month, wall.day);
  // A clock-hour cue only; this is not an astronomical sunrise estimate.
  bool get nightHours => wall.hour < 6 || wall.hour >= 19;

  int dayShift(CityReading local) =>
      _civilDay.difference(local._civilDay).inDays;
  String relativeDay(CityReading local) {
    final difference = dayShift(local);
    if (difference == 0) return '同日';
    if (difference == -1) return '前一天';
    if (difference == 1) return '后一天';
    return difference > 0
        ? '后 ${difference.abs()} 天'
        : '前 ${difference.abs()} 天';
  }

  String difference(CityReading local) {
    final minutes = offsetMinutes - local.offsetMinutes;
    if (minutes == 0) return '与本机同一时间';
    final hours = minutes.abs() ~/ 60;
    final part = minutes.abs() % 60;
    return '比本机${minutes > 0 ? '快' : '慢'}'
        '${hours == 0 ? '' : ' $hours 小时'}'
        '${part == 0 ? '' : ' $part 分钟'}';
  }

  String get copyText => '$date $clock ($offset)';
}

class WorldTimeSource {
  static const channel = MethodChannel('clock_calendar_app/world_time');

  static Future<Map<String, int>> offsets(DateTime instant) async {
    try {
      final response = await channel
          .invokeMethod<Object?>(
              'offsets', instant.toUtc().millisecondsSinceEpoch)
          .timeout(const Duration(seconds: 3));
      if (response is! Map) return {};
      final values = <String, int>{};
      for (final city in worldCities) {
        final value = response[city.zone];
        if (value is int && value >= -720 && value <= 840) {
          values[city.zone] = value;
        }
      }
      return values;
    } on MissingPluginException {
      return {};
    } on PlatformException {
      return {};
    } on TimeoutException {
      return {};
    } on FormatException {
      return {};
    }
  }
}

/// DateTime.utc is used as a lossless container for the entered civil fields.
/// Dart's implicit local constructor would silently normalize gaps and pick
/// one side of a repeated hour.
abstract final class WorldTimeInput {
  static final _pattern = RegExp(
    r'^(\d{4})[-./](\d{1,2})[-./](\d{1,2})\s+(\d{1,2}):(\d{2})$',
  );

  static DateTime? parse(String text) {
    final value = text
        .replaceAll('：', ':')
        .replaceAll('年', '-')
        .replaceAll('月', '-')
        .replaceAll('日', ' ');
    final parts = _pattern.firstMatch(value.trim());
    if (parts == null) return null;
    int get(int i) => int.parse(parts[i]!);
    final year = get(1), month = get(2), day = get(3);
    final hour = get(4), minute = get(5);
    if (year < 1970 || year > 2100 || hour > 23 || minute > 59) return null;
    final wall = DateTime.utc(year, month, day, hour, minute);
    return wall.month == month && wall.day == day ? wall : null;
  }

  /// Probe both sides of a possible local offset change. Only return instants
  /// that round-trip to the requested wall time, ordered by actual UTC time.
  static List<DateTime> matches(
    DateTime wall,
    int Function(DateTime utc) offsetAt,
  ) {
    final answers = <DateTime>{};
    for (final delta in const [-1, 0, 1]) {
      final offset = offsetAt(wall.add(Duration(days: delta)));
      final utc = wall.subtract(Duration(minutes: offset));
      if (offsetAt(utc) == offset) answers.add(utc);
    }
    return answers.toList()..sort();
  }

  static bool supported(DateTime utc) => utc.year >= 1970 && utc.year <= 2100;
}
