import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'package:flutter/services.dart';

import '../utils/chinese_holidays.dart';
import '../services/holiday_data.dart';
import '../theme/glass_theme.dart';

/// Holds the visible month and selected date while the window swaps views.
class CalendarController {
  CalendarController({DateTime? initialDate}) {
    final date = initialDate ?? DateTime.now();
    _selectedDate = date;
    _displayDate = date;
  }

  late DateTime _selectedDate;
  late DateTime _displayDate;

  DateTime get selectedDate => _selectedDate;
  DateTime get displayDate => _displayDate;

  void selectDate(DateTime date) => _selectedDate = date;
  void showMonth(DateTime date) => _displayDate = date;
}

class CalendarWidget extends StatefulWidget {
  const CalendarWidget({
    super.key,
    this.autoUpdate = true,
    this.controller,
  });

  final bool autoUpdate;
  final CalendarController? controller;

  @override
  State<CalendarWidget> createState() => _CalendarWidgetState();
}

class _CalendarWidgetState extends State<CalendarWidget> {
  late DateTime _selectedDate;
  late DateTime _displayDate;
  final HolidayData _holidayData = HolidayData();
  final Set<int> _loadedYears = {};
  bool _updating = false;
  String? _updateStatus;
  Timer? _automaticUpdateTimer;
  Directory get _cacheDirectory => Directory(
      '${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}/clock_calendar_app/holidays');

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = widget.controller?.selectedDate ?? now;
    _displayDate = widget.controller?.displayDate ?? now;
    _loadYears(_displayDate.year);
    if (widget.autoUpdate) {
      _automaticUpdateTimer =
          Timer(const Duration(seconds: 10), _automaticUpdate);
    }
  }

  @override
  void didUpdateWidget(covariant CalendarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      final now = DateTime.now();
      _selectedDate = widget.controller?.selectedDate ?? now;
      _displayDate = widget.controller?.displayDate ?? now;
      _loadedYears.clear();
      _loadYears(_displayDate.year);
    }
    if (oldWidget.autoUpdate != widget.autoUpdate) {
      _automaticUpdateTimer?.cancel();
      _automaticUpdateTimer = widget.autoUpdate
          ? Timer(const Duration(seconds: 10), _automaticUpdate)
          : null;
    }
  }

  @override
  void dispose() {
    _automaticUpdateTimer?.cancel();
    super.dispose();
  }

  Future<void> _automaticUpdate() async {
    final marker = File('${_cacheDirectory.path}/last-attempt.txt');
    try {
      final previous = DateTime.tryParse(await marker.readAsString());
      if (previous != null &&
          DateTime.now().difference(previous) < const Duration(days: 7)) return;
    } catch (_) {
      // A missing marker means this installation has not checked yet.
    }
    if (!mounted || !widget.autoUpdate) return;
    try {
      await _cacheDirectory.create(recursive: true);
      await marker.writeAsString(DateTime.now().toIso8601String());
    } catch (_) {
      return;
    }
    if (mounted && widget.autoUpdate) await _updateYear();
  }

  Future<void> _loadYears(int year) async {
    for (final y in [year - 1, year, year + 1]) {
      if (!_loadedYears.add(y)) continue;
      try {
        final bundled = await rootBundle.loadString('assets/holidays/$y.json');
        await _holidayData.loadYear(y, bundled, _cacheDirectory);
      } catch (_) {
        await _holidayData.loadCachedYear(y, _cacheDirectory);
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _updateYear() async {
    if (_updating) return;
    final year = _displayDate.year;
    setState(() {
      _updating = true;
      _updateStatus = null;
    });
    final success =
        await _holidayData.updateYear(year, _cacheDirectory, (y) async {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      try {
        final request = await client.getUrl(Uri.https(
            'raw.githubusercontent.com',
            '/NateScarlet/holiday-cn/master/$y.json'));
        final response =
            await request.close().timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) throw const HttpException('下载失败');
        return await utf8.decoder
            .bind(response)
            .join()
            .timeout(const Duration(seconds: 15));
      } finally {
        client.close(force: true);
      }
    });
    if (mounted) {
      setState(() {
        _updating = false;
        _updateStatus = success ? '更新成功' : '更新失败，保留已有数据';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final today = DateTime.now();
    final monthHolidays = ChineseHolidaysUtil.getMonthHolidays(
      _displayDate.year,
      _displayDate.month,
    );
    final holidayDays = <int, List<ChineseHoliday>>{};
    for (final holiday in monthHolidays) {
      (holidayDays[holiday.date.day] ??= []).add(holiday);
    }
    final selectedInfo = ChineseHolidaysUtil.getDayInfo(_selectedDate);

    return Material(
      color: Colors.transparent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final firstDayOffset = _getFirstDayOfMonth(_displayDate);
          final daysInMonth = _getDaysInMonth(_displayDate);
          final rows = ((firstDayOffset + daysInMonth + 6) ~/ 7);

          final compact = height < 540;
          final daySpacing = math
              .max(width * (compact ? 0.012 : 0.02), compact ? 4 : 6)
              .toDouble();
          final headerSpacing = math
              .max(width * (compact ? 0.014 : 0.025), compact ? 8 : 10)
              .toDouble();
          final crossAxisSpacing = daySpacing;

          // 关键修复：以可用「宽度」排 7 列，不再取 min(width, height) 把日历压成小方块。
          final cellWidth = (width - crossAxisSpacing * 6) / 7;

          // 估算非网格区域占用的高度，再用剩余高度反算每格尺寸，保证 6 行月历完整显示。
          final headerHeight = math.max(cellWidth * 0.46, 44).toDouble();
          final weekdayHeight =
              compact ? 32.0 : (cellWidth * 0.4).clamp(32.0, 42.0).toDouble();
          final infoHeight =
              compact ? 44.0 : math.max(cellWidth * 0.5, 56).toDouble();
          final footerHeight = compact ? 20.0 : 28.0;
          final nonGrid = headerHeight +
              weekdayHeight +
              infoHeight +
              footerHeight +
              headerSpacing * 2 +
              daySpacing * 0.7;
          // 留 8px 安全余量，保证内容严格小于可用高度，平时完全不滚动（也避免浮点误差触发滚动条）。
          final availableGrid = math.max(height - nonGrid - 8, 0.0);
          final cellHeight = ((availableGrid - (rows - 1) * daySpacing) / rows)
              .clamp(30.0, 220.0);
          final aspectRatio = (cellWidth / cellHeight)
              .clamp(0.5, compact ? 2.8 : 1.5)
              .toDouble();

          // 文案随格子整体放大。
          final scale = (cellWidth / 52).clamp(0.95, 1.9).toDouble();

          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(width),
                SizedBox(height: headerSpacing),
                SizedBox(
                  height: weekdayHeight,
                  child: _WeekdayHeader(
                    scale: scale,
                  ),
                ),
                SizedBox(height: daySpacing * 0.7),
                GridView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  shrinkWrap: true,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: daySpacing,
                    crossAxisSpacing: crossAxisSpacing,
                    childAspectRatio: aspectRatio,
                  ),
                  itemCount: firstDayOffset + daysInMonth,
                  itemBuilder: (context, index) {
                    if (index < firstDayOffset) {
                      return const SizedBox();
                    }

                    final day = index - firstDayOffset + 1;
                    final date =
                        DateTime(_displayDate.year, _displayDate.month, day);
                    final isSelected = _isSameDay(date, _selectedDate);
                    final isToday = _isSameDay(date, today);
                    final events = holidayDays[day];
                    final holiday =
                        events == null || events.isEmpty ? null : events.first;
                    final holidayColor = holiday == null
                        ? null
                        : _CalendarWidgetState._holidayColor(holiday.type);

                    return _DayCell(
                      day: day,
                      isSelected: isSelected,
                      isToday: isToday,
                      isWeekend: (date.weekday == 6 || date.weekday == 7) &&
                          _holidayData.lookup(date)?.isOffDay != false,
                      officialDay: _holidayData.lookup(date),
                      holiday: holiday,
                      lunarText: ChineseHolidaysUtil.getDayInfo(date)
                          .lunarDate
                          .split('年')
                          .last,
                      holidayColor: holidayColor,
                      colorScheme: colorScheme,
                      scale: scale,
                      cellWidth: cellWidth,
                      onTap: () => _selectDate(day),
                    );
                  },
                ),
                SizedBox(height: compact ? 8 : headerSpacing),
                _buildSelectedInfo(
                  selectedInfo,
                  compact: compact,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _updating ? null : _updateYear,
                    icon: Icon(
                        _updating ? Icons.sync_rounded : Icons.refresh_rounded,
                        size: 15),
                    label:
                        Text(_updateStatus ?? (_updating ? '更新中' : '更新节假日数据')),
                    style: TextButton.styleFrom(
                      foregroundColor: GlassPalette.mutedInk,
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: const Size(0, 26),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      textStyle: const TextStyle(fontSize: 10),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(double width) {
    return Row(
      children: [
        _HeaderButton(
          icon: Icons.chevron_left_rounded,
          tooltip: '上个月',
          onPressed: _previousMonth,
          width: width,
        ),
        Expanded(
          child: Padding(
            padding:
                EdgeInsets.symmetric(horizontal: math.max(width * 0.025, 8)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${_displayDate.year}年${_displayDate.month}月',
                  style: TextStyle(
                    fontFamily: 'Cascadia Mono',
                    fontSize: math.max(math.min(width * 0.04, 25), 17),
                    fontWeight: FontWeight.w700,
                    color: GlassPalette.ink,
                    letterSpacing: -.5,
                    height: 1,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  '月历  ·  农历与节气',
                  style: TextStyle(
                    color: GlassPalette.mutedInk,
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    letterSpacing: .8,
                  ),
                ),
              ],
            ),
          ),
        ),
        _HeaderButton(
          icon: Icons.chevron_right_rounded,
          tooltip: '下个月',
          onPressed: _nextMonth,
          width: width,
        ),
        const SizedBox(width: 3),
        Tooltip(
          message: '返回今天',
          child: TextButton(
            onPressed: _returnToday,
            style: TextButton.styleFrom(
              foregroundColor: GlassPalette.accentDeep,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle:
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
            child: const Text('今天'),
          ),
        ),
      ],
    );
  }

  Widget _buildSelectedInfo(ChineseDayInfo info, {required bool compact}) {
    final weekday = const [
      '周一',
      '周二',
      '周三',
      '周四',
      '周五',
      '周六',
      '周日'
    ][_selectedDate.weekday - 1];
    final date =
        '${_selectedDate.year}年${_selectedDate.month}月${_selectedDate.day}日 $weekday';
    final details = [
      info.lunarDate,
      if (info.zodiac.isNotEmpty) '${info.zodiac}年',
      ...info.events.map((e) => e.name),
      if (_holidayData.lookup(_selectedDate) case final day?)
        '${day.name}${day.isOffDay ? '休息' : '补班'}',
    ].join(' · ');
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 2 : 5),
      child: Row(
        children: [
          Container(
            width: 2,
            height: compact ? 30 : 38,
            color: GlassPalette.accentDeep,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(date,
                    style: TextStyle(
                        fontSize: compact ? 12 : 14,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: compact ? 10 : 11,
                        color: GlassPalette.mutedInk)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _selectDate(int day) {
    setState(() {
      _selectedDate = DateTime(_displayDate.year, _displayDate.month, day);
      widget.controller?.selectDate(_selectedDate);
    });
    HapticFeedback.lightImpact();
  }

  void _returnToday() {
    final now = DateTime.now();
    setState(() {
      _selectedDate = now;
      _displayDate = now;
      widget.controller?.selectDate(now);
      widget.controller?.showMonth(now);
    });
    _loadYears(now.year);
  }

  void _previousMonth() {
    setState(() {
      _displayDate = DateTime(_displayDate.year, _displayDate.month - 1);
      widget.controller?.showMonth(_displayDate);
    });
    _loadYears(_displayDate.year);
  }

  void _nextMonth() {
    setState(() {
      _displayDate = DateTime(_displayDate.year, _displayDate.month + 1);
      widget.controller?.showMonth(_displayDate);
    });
    _loadYears(_displayDate.year);
  }

  int _getDaysInMonth(DateTime date) =>
      DateTime(date.year, date.month + 1, 0).day;

  int _getFirstDayOfMonth(DateTime date) =>
      DateTime(date.year, date.month, 1).weekday % 7;

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static Color _holidayColor(HolidayType type) {
    switch (type) {
      case HolidayType.holiday:
        return const Color(0xFFAA7469);
      case HolidayType.festival:
        return const Color(0xFFA58A58);
      case HolidayType.solarTerm:
        return const Color(0xFF5C8B79);
    }
  }
}

class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader({
    required this.scale,
  });

  final double scale;

  @override
  Widget build(BuildContext context) {
    const labels = ['日', '一', '二', '三', '四', '五', '六'];
    return Row(
      children: [
        for (int i = 0; i < 7; i++)
          Expanded(
            child: _WeekdayCell(
              label: labels[i],
              isWeekend: i == 0 || i == 6,
              scale: scale,
            ),
          ),
      ],
    );
  }
}

class _WeekdayCell extends StatelessWidget {
  const _WeekdayCell({
    required this.label,
    required this.isWeekend,
    required this.scale,
  });

  final String label;
  final bool isWeekend;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      alignment: Alignment.center,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'SF Pro Text',
          fontFamilyFallback: const [
            'Noto Sans SC',
            'PingFang SC',
            'Microsoft YaHei',
            'Segoe UI',
            'sans-serif',
          ],
          fontSize: (12.0 * scale).clamp(11.0, 16.0),
          fontWeight: FontWeight.w600,
          color: isWeekend
              ? const Color(0xFF66877E)
              : colorScheme.onSurfaceVariant.withAlpha(195),
          letterSpacing: 0.15,
        ),
      ),
    );
  }
}

const _calendarCellBorderRadius = 12.0;

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.isWeekend,
    required this.holiday,
    required this.holidayColor,
    required this.lunarText,
    required this.officialDay,
    required this.colorScheme,
    required this.scale,
    required this.cellWidth,
    required this.onTap,
  });

  final int day;
  final bool isSelected;
  final bool isToday;
  final bool isWeekend;
  final ChineseHoliday? holiday;
  final String lunarText;
  final HolidayDay? officialDay;
  final Color? holidayColor;
  final ColorScheme colorScheme;
  final double scale;
  final double cellWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textColor = isSelected ? Colors.white : GlassPalette.ink;
    final daySize = (cellWidth * 0.30).clamp(14.0, 24.0);
    final holidaySize = (cellWidth * 0.16).clamp(9.0, 13.0);

    final accessibilityLabel = [
      '$day',
      holiday?.name ?? lunarText,
      if (officialDay != null) officialDay!.name,
    ].where((part) => part.isNotEmpty).toSet().join(' · ');

    return Tooltip(
      message: accessibilityLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(_calendarCellBorderRadius),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          decoration: isSelected
              ? const BoxDecoration(
                  color: GlassPalette.selected,
                  shape: BoxShape.circle,
                )
              : null,
          child: Stack(
            children: [
              if (officialDay != null && !isSelected)
                Positioned(
                  right: 4,
                  top: 2,
                  child: Text(
                    officialDay!.isOffDay ? '休' : '班',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: isSelected
                          ? Colors.white.withAlpha(230)
                          : officialDay!.isOffDay
                              ? GlassPalette.holiday
                              : GlassPalette.accentDeep,
                    ),
                  ),
                ),
              if (holiday != null && !isSelected)
                Positioned(
                  bottom: 5,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: holidayColor ?? GlassPalette.holiday,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              if (isToday && !isSelected)
                Positioned(
                  top: 7,
                  right: 8,
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: const BoxDecoration(
                      color: GlassPalette.accentDeep,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$day',
                        style: TextStyle(
                          fontFamily: 'SF Pro Text',
                          fontFamilyFallback: const [
                            'Noto Sans SC',
                            'PingFang SC',
                            'Microsoft YaHei',
                            'Segoe UI',
                            'sans-serif',
                          ],
                          fontSize: daySize,
                          fontWeight: isSelected || isToday
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: textColor,
                          height: 1.1,
                        ),
                      ),
                      if (holiday != null || lunarText.isNotEmpty)
                        Padding(
                          padding:
                              EdgeInsets.only(top: math.max(2 * scale, 1.5)),
                          child: Text(
                            holiday?.name ?? lunarText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'SF Pro Text',
                              fontFamilyFallback: const [
                                'Noto Sans SC',
                                'PingFang SC',
                                'Microsoft YaHei',
                                'Segoe UI',
                                'sans-serif',
                              ],
                              fontSize: holidaySize,
                              fontWeight: FontWeight.w600,
                              color: isSelected
                                  ? Colors.white
                                  : isToday
                                      ? GlassPalette.accentDeep
                                      : holidayColor ??
                                          (isWeekend
                                              ? GlassPalette.accentDeep
                                                  .withAlpha(190)
                                              : colorScheme.onSurfaceVariant),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    required this.width,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double width;

  @override
  Widget build(BuildContext context) {
    final buttonSize = (width * 0.05).clamp(34.0, 52.0);
    final iconSize = buttonSize * 0.5;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: buttonSize.toDouble(),
          height: buttonSize.toDouble(),
          child: Icon(
            icon,
            size: iconSize.toDouble(),
            color: GlassPalette.mutedInk,
          ),
        ),
      ),
    );
  }
}
