import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../agenda/agenda.dart';
import '../services/clipboard_writer.dart';
import '../services/holiday_data.dart';
import '../theme/glass_theme.dart';
import '../utils/chinese_holidays.dart';

/// Browsing a different month does not discard the selected day. [jumpTo]
/// changes both together, e.g. when invoked from a keyboard shortcut.
class CalendarController extends ChangeNotifier {
  CalendarController({DateTime? initialDate}) {
    final date = initialDate ?? DateTime.now();
    _selectedDate = date;
    _displayDate = date;
  }

  late DateTime _selectedDate;
  late DateTime _displayDate;

  DateTime get selectedDate => _selectedDate;
  DateTime get displayDate => _displayDate;
  void selectDate(DateTime date) {
    _selectedDate = date;
    notifyListeners();
  }

  void showMonth(DateTime date) {
    _displayDate = date;
    notifyListeners();
  }

  void jumpTo(DateTime date) {
    _displayDate = DateTime(date.year, date.month);
    _selectedDate = DateUtils.dateOnly(date);
    notifyListeners();
  }
}

class CalendarWidget extends StatefulWidget {
  const CalendarWidget({
    super.key,
    this.autoUpdate = true,
    this.controller,
    this.agenda,
    this.cacheDirectory,
    this.now,
  });

  final bool autoUpdate;
  final CalendarController? controller;
  final AgendaController? agenda;

  /// Root of this profile’s holiday data, not a parent app-data folder.
  final Directory? cacheDirectory;
  final DateTime Function()? now;

  @override
  State<CalendarWidget> createState() => _CalendarWidgetState();
}

// NotoSansSC-VF defaults to its lightest axis on older desktop engines.
// Request an actual stroke weight, not just synthetic bold on hairline text.
const _captionWeight = [FontVariation('wght', 440)];
const _titleWeight = [FontVariation('wght', 615)];
const _weekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

bool _sameMonth(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month;

String _dateLabel(DateTime d) =>
    '${d.year}年${d.month}月${d.day}日 ${_weekdayNames[d.weekday - 1]}';

// Work with civil dates, not elapsed 24-hour periods across DST boundaries.
DateTime _utcDay(DateTime d) => DateTime.utc(d.year, d.month, d.day);

String _relativeDate(DateTime date, DateTime current) {
  final distance = _utcDay(date).difference(_utcDay(current)).inDays;
  return switch (distance) {
    0 => '今天',
    1 => '明天',
    -1 => '昨天',
    > 1 => '$distance 天后',
    _ => '${-distance} 天前',
  };
}

String _isoWeek(DateTime date) {
  final thursday = _utcDay(date).add(Duration(days: 4 - date.weekday));
  final week = 1 + thursday.difference(DateTime.utc(thursday.year)).inDays ~/ 7;
  return '${thursday.year} 年第 $week 周';
}

String _dayDetails(ChineseDayInfo info, HolidayDay? official) {
  if (info.zodiac.isEmpty) return '农历可查 1900 至 2100 年';
  return [
    info.lunarDate,
    '${info.zodiac}年',
    for (final event in info.events)
      if (event.name != official?.name) event.name,
    if (official != null) '${official.name}${official.isOffDay ? '休息' : '补班'}',
  ].join(' · ');
}

enum _DayAction { agenda, copy }

class _CalendarWidgetState extends State<CalendarWidget> {
  late DateTime _today;
  late CalendarController _controller;
  DateTime get _selectedDate => _controller.selectedDate;
  DateTime get _displayDate => _controller.displayDate;
  final _gridFocus = FocusNode(debugLabel: 'calendar days');
  late DateTime _cacheMonth;
  late List<ChineseDayInfo> _monthInfo;
  HolidayData _holidayData = HolidayData();
  final Set<int> _loadedYears = {};
  final Set<int> _loadingYears = {};
  bool _updating = false;
  String? _updateStatus;
  Timer? _automaticUpdateTimer;
  Timer? _todayTimer;
  Timer? _noticeTimer;
  String? _copyNotice;
  bool _menuOpen = false;
  bool _visible = false;
  Directory get _cacheDirectory =>
      widget.cacheDirectory ??
      Directory(
          '${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}/clock_calendar_app/holidays');
  DateTime _now() => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _today = DateUtils.dateOnly(_now());
    _attachController();
    widget.agenda?.addListener(_agendaChanged);
    if (widget.autoUpdate) {
      _automaticUpdateTimer =
          Timer(const Duration(seconds: 10), _automaticUpdate);
    }
  }

  void _attachController() {
    _controller = widget.controller ?? CalendarController(initialDate: _today);
    _controller.addListener(_calendarChanged);
    _refreshMonth();
  }

  void _refreshMonth() {
    _cacheMonth = DateTime(_displayDate.year, _displayDate.month);
    final days = DateUtils.getDaysInMonth(_cacheMonth.year, _cacheMonth.month);
    _monthInfo = List.generate(
        days,
        (i) => ChineseHolidaysUtil.getDayInfo(
            DateTime(_cacheMonth.year, _cacheMonth.month, i + 1)));
    _loadYears();
  }

  void _calendarChanged() {
    _noticeTimer?.cancel();
    _copyNotice = null;
    if (!_sameMonth(_cacheMonth, _displayDate)) {
      if (_cacheMonth.year != _displayDate.year) _updateStatus = null;
      _refreshMonth();
    } else if (_selectedDate.year != _displayDate.year) {
      _loadYears();
    }
    setState(() {});
  }

  void _agendaChanged() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.of(context);
    if (_visible == visible) return;
    _visible = visible;
    _syncToday();
  }

  // Follow midnight only when the user hasn't selected or browsed elsewhere.
  // Recheck on resume and at most once a minute for system time changes.
  void _syncToday() {
    _todayTimer?.cancel();
    if (!_visible) return;
    final now = _now();
    final today = DateUtils.dateOnly(now);
    if (!DateUtils.isSameDay(today, _today)) {
      final follows = DateUtils.isSameDay(_selectedDate, _today) &&
          _sameMonth(_today, _displayDate);
      _today = today;
      if (follows) {
        _controller.jumpTo(today);
      } else {
        setState(() {});
      }
    }
    final minute = const Duration(minutes: 1) -
        Duration(
            seconds: now.second,
            milliseconds: now.millisecond,
            microseconds: now.microsecond);
    _todayTimer = Timer(minute, _syncToday);
  }

  @override
  void didUpdateWidget(covariant CalendarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final cacheChanged =
        oldWidget.cacheDirectory?.path != widget.cacheDirectory?.path;
    if (cacheChanged) {
      _noticeTimer?.cancel();
      _copyNotice = null;
      _holidayData = HolidayData();
      _loadedYears.clear();
      _loadingYears.clear();
      _updating = false;
      _updateStatus = null;
    }
    if (oldWidget.controller != widget.controller) {
      _controller.removeListener(_calendarChanged);
      if (oldWidget.controller == null) _controller.dispose();
      _updateStatus = null;
      _attachController();
    } else if (cacheChanged) {
      _loadYears();
    }
    if (oldWidget.agenda != widget.agenda) {
      oldWidget.agenda?.removeListener(_agendaChanged);
      widget.agenda?.addListener(_agendaChanged);
    }
    if (oldWidget.now != widget.now) _syncToday();
    if (cacheChanged || oldWidget.autoUpdate != widget.autoUpdate) {
      _automaticUpdateTimer?.cancel();
      _automaticUpdateTimer = widget.autoUpdate
          ? Timer(const Duration(seconds: 10), _automaticUpdate)
          : null;
    }
  }

  @override
  void dispose() {
    _automaticUpdateTimer?.cancel();
    _todayTimer?.cancel();
    _noticeTimer?.cancel();
    _controller.removeListener(_calendarChanged);
    if (widget.controller == null) _controller.dispose();
    widget.agenda?.removeListener(_agendaChanged);
    _gridFocus.dispose();
    super.dispose();
  }

  bool _canUpdate(int year) =>
      !_updating &&
      !_loadingYears.contains(year) &&
      year >= 1900 &&
      year <= 2100;

  Future<void> _automaticUpdate() async {
    final year = _displayDate.year;
    final data = _holidayData;
    // A skipped check (loading cache, invalid year or changed profile)
    // must not lock out a real refresh for a week.
    bool ready() =>
        mounted &&
        widget.autoUpdate &&
        data == _holidayData &&
        _displayDate.year == year &&
        _canUpdate(year);
    if (!ready()) return;
    final directory = _cacheDirectory;
    final marker = File('${directory.path}/last-attempt.txt');
    try {
      final previous = DateTime.tryParse(await marker.readAsString());
      if (previous != null &&
          DateTime.now().difference(previous) < const Duration(days: 7)) return;
    } catch (_) {
      // A missing marker means this installation has not checked yet.
    }
    if (!ready()) return;
    try {
      await directory.create(recursive: true);
      if (!ready()) return;
      await marker.writeAsString(DateTime.now().toIso8601String());
    } catch (_) {
      return;
    }
    if (mounted && widget.autoUpdate && data == _holidayData) {
      await _updateYear(year);
    }
  }

  void _loadYears() {
    final year = _displayDate.year;
    final selected = _selectedDate.year;
    final data = _holidayData;
    final directory = _cacheDirectory;
    // Start the visible year first. I/O for an adjacent year's cache must not
    // block this month. Never publish a completion to a replacement profile.
    // A restored selection can be years away from the month being browsed.
    // Both dates need their neighboring years for cross-year holiday entries.
    for (final y in {
      year,
      selected,
      year - 1,
      year + 1,
      selected - 1,
      selected + 1
    }) {
      if (y < 1900 ||
          y > 2100 ||
          _loadedYears.contains(y) ||
          !_loadingYears.add(y)) continue;
      _loadYear(y, data, directory);
    }
  }

  Future<void> _loadYear(int y, HolidayData data, Directory directory) async {
    try {
      final bundled = await rootBundle.loadString('assets/holidays/$y.json');
      await data.loadYear(y, bundled, directory);
    } catch (_) {
      await data.loadCachedYear(y, directory);
    }
    if (!mounted || data != _holidayData) return;
    _loadingYears.remove(y);
    _loadedYears.add(y);
    if ((_displayDate.year - y).abs() <= 1 ||
        (_selectedDate.year - y).abs() <= 1) setState(() {});
  }

  Future<void> _updateYear([int? requestedYear]) async {
    final year = requestedYear ?? _displayDate.year;
    if (!_canUpdate(year)) return;
    final data = _holidayData;
    setState(() {
      _updating = true;
      _updateStatus = null;
    });
    final success = await data.updateYear(year, _cacheDirectory, (y) async {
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
    if (mounted && data == _holidayData) {
      setState(() {
        _updating = false;
        if (_displayDate.year == year) {
          _updateStatus = success ? '更新成功' : '更新失败，保留已有数据';
        }
      });
    }
  }

  void _pick(DateTime date) {
    if (date.year < 1 || date.year > 9999) return;
    _controller.jumpTo(date);
    _gridFocus.requestFocus();
  }

  void _browse(DateTime month) {
    if (month.year >= 1 && month.year <= 9999) _controller.showMonth(month);
  }

  Future<void> _chooseMonth() async {
    final selected = await showDialog<DateTime>(
      context: context,
      builder: (context) => _MonthPicker(initial: _displayDate),
    );
    if (mounted && selected != null) {
      _browse(selected);
      _gridFocus.requestFocus();
    }
  }

  void _openAgenda([DateTime? date]) {
    final agenda = widget.agenda;
    if (agenda != null) {
      showAgendaDialog(context,
          controller: agenda,
          initialDate: date ?? _selectedDate,
          now: widget.now);
    }
  }

  Future<void> _dayMenu(DateTime date, Offset globalPoint) async {
    if (!_visible || _menuOpen) return;
    final overlay = Navigator.of(context).overlay?.context.findRenderObject();
    if (overlay is! RenderBox) return;
    _menuOpen = true;
    final controller = _controller;
    final agenda = widget.agenda;
    _pick(date);
    final point = overlay.globalToLocal(globalPoint);
    _DayAction? action;
    try {
      action = await showMenu<_DayAction>(
        context: context,
        semanticLabel: _dateLabel(date),
        position: RelativeRect.fromRect(
            point & const Size(1, 1), Offset.zero & overlay.size),
        items: [
          if (agenda != null)
            const PopupMenuItem(
                value: _DayAction.agenda,
                child: _DayMenuItem(Icons.event_note_rounded, '当日日程')),
          const PopupMenuItem(
              value: _DayAction.copy,
              child: _DayMenuItem(Icons.content_copy_rounded, '复制日期')),
        ],
      );
    } finally {
      _menuOpen = false;
    }
    if (!mounted ||
        !_visible ||
        controller != _controller ||
        agenda != widget.agenda) return;
    if (action == _DayAction.agenda) {
      _openAgenda(date);
    } else if (action == _DayAction.copy) {
      // No clipboard access on selection or menu dismissal. Do not include
      // agenda details when copying a bare calendar date.
      final text = AgendaEntry.dayKey(date);
      String message;
      try {
        await writeClipboardText(text);
        message = '已复制 $text';
      } on PlatformException {
        message = '复制失败，请稍后重试';
      } on MissingPluginException {
        message = '此设备暂不支持复制';
      }
      if (!mounted || !_visible || controller != _controller) return;
      _noticeTimer?.cancel();
      setState(() => _copyNotice = message);
      _noticeTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copyNotice = null);
      });
    }
  }

  KeyEventResult _onGridKey(FocusNode node, KeyEvent event) {
    if (!_visible || event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    if (const [
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.altRight,
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.metaRight,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight
    ].any(keys.contains)) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final selectionVisible = _sameMonth(_displayDate, _selectedDate);
    final current = selectionVisible ? _selectedDate : _cacheMonth;
    final shift = keys.contains(LogicalKeyboardKey.shiftLeft) ||
        keys.contains(LogicalKeyboardKey.shiftRight);
    if (key == LogicalKeyboardKey.contextMenu ||
        (shift && key == LogicalKeyboardKey.f10)) {
      final grid = node.context?.findRenderObject();
      if (event is KeyDownEvent && grid is RenderBox) {
        final offset = _cacheMonth.weekday % 7;
        final rows = (offset + _monthInfo.length + 6) ~/ 7;
        final index = offset + current.day - 1;
        final anchor = Offset(
          (index % 7 + .5) * grid.size.width / 7,
          (index ~/ 7 + .5) * grid.size.height / rows,
        );
        _dayMenu(current, grid.localToGlobal(anchor));
      }
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) {
        if (selectionVisible) {
          _openAgenda();
        } else {
          _pick(current);
        }
      }
    } else if (key == LogicalKeyboardKey.pageUp ||
        key == LogicalKeyboardKey.pageDown) {
      final month = DateTime(current.year,
          current.month + (key == LogicalKeyboardKey.pageUp ? -1 : 1));
      _pick(DateTime(
          month.year,
          month.month,
          math.min(
              current.day, DateUtils.getDaysInMonth(month.year, month.month))));
    } else if (key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end) {
      _pick(DateTime(_displayDate.year, _displayDate.month,
          key == LogicalKeyboardKey.home ? 1 : _monthInfo.length));
    } else {
      final offsets = {
        LogicalKeyboardKey.arrowLeft: -1,
        LogicalKeyboardKey.arrowRight: 1,
        LogicalKeyboardKey.arrowUp: -7,
        LogicalKeyboardKey.arrowDown: 7,
      };
      final offset = offsets[key];
      if (offset == null) return KeyEventResult.ignored;
      _pick(DateTime(current.year, current.month, current.day + offset));
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final firstOffset = _cacheMonth.weekday % 7;
    final rows = (firstOffset + _monthInfo.length + 6) ~/ 7;
    return Material(
      color: Colors.transparent,
      child: LayoutBuilder(builder: (context, box) {
        final width = box.hasBoundedWidth ? box.maxWidth : 480.0;
        final height = box.hasBoundedHeight ? box.maxHeight : 520.0;
        final inset = width < 396 ? 3.0 : (width * .025).clamp(8.0, 23.0);
        final area = math.max(width - 2 * inset, 210.0);
        final compact = area < 449 || height < 515;
        final shallow = height < 437;
        final gap = shallow ? 2.0 : (compact ? 3.0 : 6.0);
        final cellWidth = (area - gap * 6) / 7;
        final header = shallow ? 37.0 : (compact ? 43.0 : 51.0);
        final weekdays = shallow ? 22.0 : (compact ? 29.0 : 35.0);
        final info = shallow ? 48.0 : (compact ? 58.0 : 67.0);
        final footer = shallow ? 27.0 : (compact ? 29.0 : 32.0);
        final space = shallow ? 2.0 : (compact ? 5.0 : 8.0);

        // Allocate a real main axis extent for each row. Clamping aspect
        // ratios made six-week months spill out of wide, short windows.
        final reserved = header + weekdays + space * 3 + info + footer + 1;
        final cellHeight = ((height - reserved - gap * (rows - 1) - 1) / rows)
            .clamp(shallow ? 36.0 : 41.0, 139.0);
        final short = cellHeight < 47 || cellWidth < 48;
        final selectedInfo = _sameMonth(_displayDate, _selectedDate)
            ? _monthInfo[_selectedDate.day - 1]
            : ChineseHolidaysUtil.getDayInfo(_selectedDate);
        final headers = ['日', '一', '二', '三', '四', '五', '六'];
        final calendar = SizedBox(
            width: area,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: header, child: _buildHeader(area)),
                SizedBox(height: space),
                SizedBox(
                    height: weekdays,
                    child: Row(children: [
                      for (int i = 0; i < 7; i++) ...[
                        if (i != 0) SizedBox(width: gap),
                        Expanded(
                            child: Center(
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(headers[i],
                                        style: TextStyle(
                                          fontFamily: 'Noto Sans SC',
                                          fontVariations: _captionWeight,
                                          fontWeight: FontWeight.w600,
                                          color: i == 0 || i == 6
                                              ? GlassPalette.accentDeep
                                              : GlassPalette.mutedInk,
                                          fontSize: compact ? 12 : 14,
                                        ))))),
                      ]
                    ])),
                SizedBox(height: space),
                Focus(
                  focusNode: _gridFocus,
                  onKeyEvent: _onGridKey,
                  onFocusChange: (_) => setState(() {}),
                  child: ExcludeFocus(
                      child: GridView.builder(
                    key: const ValueKey('chrono-month-grid'),
                    padding: EdgeInsets.zero,
                    primary: false,
                    physics: const NeverScrollableScrollPhysics(),
                    shrinkWrap: true,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        mainAxisSpacing: gap,
                        crossAxisSpacing: gap,
                        mainAxisExtent: cellHeight),
                    itemCount: firstOffset + _monthInfo.length,
                    itemBuilder: (context, index) {
                      if (index < firstOffset) return const SizedBox.shrink();
                      final day = index - firstOffset + 1;
                      final date =
                          DateTime(_displayDate.year, _displayDate.month, day);
                      final selected = DateUtils.isSameDay(date, _selectedDate);
                      return _DayCell(
                        date: date,
                        selected: selected,
                        today: DateUtils.isSameDay(date, _today),
                        focused: _gridFocus.hasFocus &&
                            (selected ||
                                (day == 1 && !_sameMonth(date, _selectedDate))),
                        short: short,
                        cellWidth: cellWidth,
                        cellHeight: cellHeight,
                        info: _monthInfo[day - 1],
                        officialDay: _holidayData.lookup(date),
                        count: widget.agenda?.countFor(date) ?? 0,
                        pending: widget.agenda?.pendingFor(date) ?? 0,
                        onTap: () => _pick(date),
                        onMenu: (position) => _dayMenu(date, position),
                      );
                    },
                  )),
                ),
                SizedBox(height: space),
                Divider(
                    height: 1,
                    thickness: 1,
                    color: GlassPalette.edgeSoft.withAlpha(62)),
                SizedBox(
                    height: info,
                    child: _buildSelectedInfo(selectedInfo, compact: compact)),
                SizedBox(height: footer, child: _buildFooter(area)),
              ],
            ));
        final content = SingleChildScrollView(
          primary: false,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: calendar,
          ),
        );
        // During native mini-window transitions even ~200 px can be supplied.
        if (width < area + 2 * inset - .001) {
          return SingleChildScrollView(
            primary: false,
            scrollDirection: Axis.horizontal,
            child: content,
          );
        }
        return content;
      }),
    );
  }

  Widget _buildHeader(double width) {
    final prev = DateTime(_displayDate.year, _displayDate.month - 1);
    final next = DateTime(_displayDate.year, _displayDate.month + 1);
    return Row(children: [
      Expanded(
          child: Align(
              alignment: Alignment.centerLeft,
              child: Tooltip(
                message: '选择年月',
                child: InkWell(
                  onTap: _chooseMonth,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${_displayDate.year}年${_displayDate.month}月',
                                style: TextStyle(
                                    fontFamily: 'Noto Sans SC',
                                    fontVariations: _titleWeight,
                                    fontSize: (width * .042).clamp(18.0, 25.0),
                                    height: 1.25,
                                    fontWeight: FontWeight.w700,
                                    color: GlassPalette.ink)),
                            const SizedBox(width: 4),
                            const Icon(Icons.expand_more_rounded,
                                size: 18, color: GlassPalette.mutedInk),
                          ],
                        )),
                  ),
                ),
              ))),
      SizedBox(width: width < 340 ? 4 : 10),
      _navIcon('上个月', Icons.chevron_left_rounded,
          prev.year >= 1 ? () => _browse(prev) : null),
      Tooltip(
          message: '返回今天',
          child: TextButton(
            onPressed: () => _pick(_now()),
            style: TextButton.styleFrom(
              foregroundColor: GlassPalette.accentDeep,
              backgroundColor: GlassPalette.accent.withAlpha(20),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 33),
              fixedSize: Size(width < 337 ? 48 : 58, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                  fontFamily: 'Noto Sans SC',
                  fontVariations: _captionWeight,
                  fontSize: 13,
                  fontWeight: FontWeight.w700),
            ),
            child: const FittedBox(fit: BoxFit.scaleDown, child: Text('今天')),
          )),
      _navIcon('下个月', Icons.chevron_right_rounded,
          next.year <= 9999 ? () => _browse(next) : null),
    ]);
  }

  Widget _buildSelectedInfo(ChineseDayInfo info, {required bool compact}) {
    final details = _dayDetails(info, _holidayData.lookup(_selectedDate));
    final count = widget.agenda?.countFor(_selectedDate) ?? 0;
    final pending = widget.agenda?.pendingFor(_selectedDate) ?? 0;
    final shown = _sameMonth(_selectedDate, _displayDate);
    final date = _dateLabel(_selectedDate);
    return Row(children: [
      Expanded(
          child: Tooltip(
        message: shown ? '$date\n$details' : '返回选中日期\n$date\n$details',
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: shown ? null : () => _pick(_selectedDate),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            if (!shown)
                              const Padding(
                                  padding: EdgeInsets.only(right: 5),
                                  child: Icon(Icons.near_me_outlined,
                                      size: 15,
                                      color: GlassPalette.accentDeep)),
                            Text(date,
                                style: TextStyle(
                                    fontFamily: 'Noto Sans SC',
                                    fontVariations: _titleWeight,
                                    fontSize: compact ? 14 : 16,
                                    height: 1.4,
                                    fontWeight: FontWeight.w700,
                                    color: GlassPalette.ink)),
                          ]))),
                  const SizedBox(height: 2),
                  Flexible(
                      child: Text(details,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: 'Noto Sans SC',
                              fontVariations: _captionWeight,
                              fontSize: compact ? 11 : 13,
                              height: 1.4,
                              color: GlassPalette.mutedInk))),
                ]),
          ),
        ),
      )),
      if (widget.agenda != null) ...[
        const SizedBox(width: 5),
        Tooltip(
            message: '查看当日日程',
            child: TextButton(
              onPressed: _openAgenda,
              style: TextButton.styleFrom(
                backgroundColor: GlassPalette.selected,
                foregroundColor: Colors.white,
                fixedSize: Size(compact ? 82 : 96, compact ? 34 : 39),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: TextStyle(
                    fontFamily: 'Noto Sans SC',
                    fontVariations: _captionWeight,
                    fontWeight: FontWeight.w600,
                    fontSize: compact ? 12 : 13),
              ),
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(
                        count == 0
                            ? Icons.add_rounded
                            : (pending > 0
                                ? Icons.event_note_rounded
                                : Icons.task_alt_rounded),
                        size: 17),
                    const SizedBox(width: 4),
                    Text(count == 0
                        ? '日程'
                        : (pending > 0 ? '待办 $pending' : '已完成 $count')),
                  ])),
            )),
      ],
    ]);
  }

  Widget _buildFooter(double width) {
    final week = _isoWeek(_selectedDate);
    final relative = _relativeDate(_selectedDate, _today);
    final loading = _loadingYears.contains(_displayDate.year);
    final status = loading
        ? '读取调休数据'
        : _updating
            ? '更新中'
            : _updateStatus ??
                (_holidayData.hasYear(_displayDate.year)
                    ? '更新节假日数据'
                    : '暂无调休数据');
    return Row(children: [
      const SizedBox(width: 5),
      Expanded(
          child: Align(
              alignment: Alignment.centerLeft,
              child: Tooltip(
                  message: '周数按 ISO 规则计算，周一开始，1 月 4 日所在周为当年第 1 周',
                  excludeFromSemantics: true,
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Semantics(
                          liveRegion: _copyNotice != null,
                          child: Text(_copyNotice ?? '$relative  ·  $week',
                              style: const TextStyle(
                                  fontFamily: 'Noto Sans SC',
                                  fontVariations: _captionWeight,
                                  fontWeight: FontWeight.w500,
                                  fontSize: 12,
                                  color: GlassPalette.mutedInk))))))),
      Tooltip(
          message: '更新 ${_displayDate.year} 年节假日数据\n$status',
          child: TextButton(
            onPressed: _canUpdate(_displayDate.year) ? _updateYear : null,
            style: TextButton.styleFrom(
              foregroundColor: GlassPalette.mutedInk,
              fixedSize: Size(width < 335 ? 34 : 118, 28),
              minimumSize: const Size(0, 24),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              textStyle: const TextStyle(
                  fontFamily: 'Noto Sans SC',
                  fontVariations: _captionWeight,
                  fontSize: 11),
            ),
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(_updating ? Icons.sync_rounded : Icons.refresh_rounded,
                      size: 14),
                  if (width >= 335) ...[const SizedBox(width: 4), Text(status)],
                ])),
          )),
    ]);
  }
}

Widget _navIcon(String label, IconData icon, VoidCallback? onTap) =>
    SizedBox.square(
      dimension: 35,
      child: IconButton(
          icon: Icon(icon, size: 21),
          padding: EdgeInsets.zero,
          tooltip: label,
          color: GlassPalette.mutedInk,
          onPressed: onTap),
    );

class _DayMenuItem extends StatelessWidget {
  const _DayMenuItem(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: GlassPalette.accentDeep, size: 18),
        const SizedBox(width: 10),
        Flexible(
            child: Text(text,
                style: const TextStyle(
                    fontFamily: 'Noto Sans SC',
                    fontVariations: _captionWeight,
                    fontSize: 14))),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.info,
    required this.officialDay,
    required this.selected,
    required this.today,
    required this.focused,
    required this.cellWidth,
    required this.cellHeight,
    required this.short,
    required this.count,
    required this.pending,
    required this.onTap,
    required this.onMenu,
  });
  final DateTime date;
  final ChineseDayInfo info;
  final HolidayDay? officialDay;
  final bool selected, today, focused, short;
  final double cellWidth, cellHeight;
  final int count, pending;
  final VoidCallback onTap;
  final ValueChanged<Offset> onMenu;

  String get _lunarLabel {
    if (info.zodiac.isEmpty) return '';
    final day = info.lunarDate.split('年').last;
    if (day.endsWith('初一')) return day.substring(0, day.length - 2);
    return day.length > 2 ? day.substring(day.length - 2) : day;
  }

  @override
  Widget build(BuildContext context) {
    final event = info.events.isEmpty ? null : info.events.first;
    final weekend = date.weekday >= 6 && officialDay?.isOffDay != false;
    final lunar = event?.name ?? _lunarLabel;
    final under = selected
        ? Colors.white
        : (event?.type == HolidayType.solarTerm
            ? GlassPalette.solarTerm
            : (event != null
                ? const Color(0xffa34b32)
                : (weekend || today
                    ? GlassPalette.accentDeep
                    : GlassPalette.mutedInk)));
    final description = [
      _dateLabel(date),
      if (today) '今天',
      _dayDetails(info, officialDay),
      if (count > 0) '日程 $count 项，待办 $pending 项',
    ].join(' · ');
    final size = math.min(cellWidth, cellHeight);
    // Reserve the date number, the top-right holiday flag, and bottom
    // agenda stripe independently. At very narrow widths the flag needs
    // its own line instead of squeezing a two-digit date between margins.
    final smallFlag = short || cellWidth < 56;
    final flagSize = smallFlag ? 10.0 : 12.0;
    final flagInset = (size * .075).clamp(2.0, 4.5);
    final flagAbove = cellWidth < 45;
    final dateWidth = !flagAbove && officialDay != null
        ? cellWidth - 2 * (flagSize + flagInset + 1)
        : cellWidth;
    final radius = BorderRadius.circular((size * .235).clamp(9.0, 19.0));
    final outline = focused
        ? GlassPalette.ink
        : (today && !selected ? GlassPalette.accent : Colors.transparent);
    return Semantics(
      button: true,
      selected: selected,
      label: description,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: description,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 650),
        child: Material(
          color: selected
              ? GlassPalette.selected
              : (today
                  ? GlassPalette.today
                  : (weekend
                      ? GlassPalette.accent.withAlpha(11)
                      : Colors.transparent)),
          shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(color: outline, width: focused ? 1.8 : 1.3)),
          child: InkWell(
              borderRadius: radius,
              onTap: onTap,
              onSecondaryTapUp: (event) => onMenu(event.globalPosition),
              child: Stack(children: [
                Center(
                    child: Padding(
                  padding: EdgeInsets.only(
                      left: 2,
                      right: 2,
                      top: flagAbove ? flagSize + flagInset + 1 : 1,
                      bottom: short ? 5 : 7),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                            flex: 3,
                            child: SizedBox(
                                width: dateWidth,
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text('${date.day}',
                                        style: TextStyle(
                                            fontFamily: 'Cascadia Mono',
                                            fontWeight: selected || today
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            fontSize:
                                                (size * .35).clamp(15.0, 24.0),
                                            height: 1.12,
                                            color: selected
                                                ? Colors.white
                                                : (today || weekend
                                                    ? GlassPalette.accentDeep
                                                    : GlassPalette.ink)))))),
                        if (lunar.isNotEmpty) ...[
                          SizedBox(height: short ? 1 : 3),
                          Flexible(
                              flex: 2,
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(lunar,
                                      style: TextStyle(
                                          fontFamily: 'Noto Sans SC',
                                          fontVariations: event == null
                                              ? _captionWeight
                                              : _titleWeight,
                                          fontSize:
                                              (size * .21).clamp(10.0, 13.0),
                                          fontWeight: event == null
                                              ? FontWeight.w500
                                              : FontWeight.w700,
                                          height: 1.18,
                                          color: under)))),
                        ],
                      ]),
                )),
                if (officialDay != null)
                  Positioned(
                      right: flagInset,
                      top: flagInset,
                      child: SizedBox.square(
                          dimension: flagSize,
                          child: FittedBox(
                              child: Text(officialDay!.isOffDay ? '休' : '班',
                                  style: TextStyle(
                                      fontFamily: 'Noto Sans SC',
                                      fontVariations: _titleWeight,
                                      fontWeight: FontWeight.w800,
                                      color: selected
                                          ? Colors.white
                                          : (officialDay!.isOffDay
                                              ? GlassPalette.holiday
                                              : GlassPalette.accentDeep)))))),
                if (count > 0)
                  Positioned(
                      bottom: short ? 1 : 3,
                      left: 0,
                      right: 0,
                      child: Center(
                          child: Container(
                              key: ValueKey(
                                  'agenda-mark-${AgendaEntry.dayKey(date)}'),
                              width: pending > 0 ? 12 : 5,
                              height: 3,
                              decoration: BoxDecoration(
                                  color: selected
                                      ? Colors.white
                                      : (pending > 0
                                          ? const Color(0xff007978)
                                          : GlassPalette.mutedInk),
                                  borderRadius: BorderRadius.circular(5))))),
              ])),
        ),
      ),
    );
  }
}

class _MonthPicker extends StatefulWidget {
  const _MonthPicker({required this.initial});
  final DateTime initial;
  @override
  State<_MonthPicker> createState() => _MonthPickerState();
}

class _MonthPickerState extends State<_MonthPicker> {
  late final _year = TextEditingController(text: '${widget.initial.year}');
  int? get year {
    final value = int.tryParse(_year.text);
    return value != null && value > 0 && value <= 9999 ? value : null;
  }

  void _step(int delta) {
    final next = (year ?? widget.initial.year) + delta;
    if (next < 1 || next > 9999) return;
    setState(() => _year.text = next.toString());
  }

  void _choose(int month) {
    if (year != null) Navigator.of(context).pop(DateTime(year!, month));
  }

  @override
  void dispose() {
    _year.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      scrollable: true,
      title: const Text('选择年月'),
      content: SizedBox(
          width: 310,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              _navIcon('上一年', Icons.chevron_left_rounded,
                  year == 1 ? null : () => _step(-1)),
              Expanded(
                  child: TextField(
                controller: _year,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4)
                ],
                decoration: InputDecoration(
                    labelText: '年份',
                    isDense: true,
                    errorText: year == null ? '请填 1 至 9999' : null),
                onTap: () => _year.selection = TextSelection(
                    baseOffset: 0, extentOffset: _year.text.length),
                onSubmitted: (_) => _choose(widget.initial.month),
                onChanged: (_) => setState(() {}),
              )),
              _navIcon('下一年', Icons.chevron_right_rounded,
                  year == 9999 ? null : () => _step(1)),
            ]),
            const SizedBox(height: 14),
            for (var row = 0; row < 4; row++)
              Row(children: [
                for (int i = 1; i <= 3; i++)
                  Expanded(
                      child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: TextButton(
                      style: TextButton.styleFrom(
                          backgroundColor: year == widget.initial.year &&
                                  row * 3 + i == widget.initial.month
                              ? GlassPalette.today
                              : Colors.transparent),
                      onPressed:
                          year == null ? null : () => _choose(row * 3 + i),
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('${row * 3 + i}月')),
                    ),
                  ))
              ]),
          ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'))
      ],
    );
  }
}
