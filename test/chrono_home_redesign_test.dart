import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock_calendar_app/agenda/agenda.dart';
import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:clock_calendar_app/timing/stopwatch_controller.dart';
import 'package:clock_calendar_app/widgets/calendar_widget.dart';
import 'package:clock_calendar_app/widgets/clock_dial_painter.dart';
import 'package:clock_calendar_app/widgets/clock_widget.dart';
import 'package:clock_calendar_app/widgets/clock_workspace.dart';
import 'package:clock_calendar_app/widgets/stopwatch_view.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _capture = String.fromEnvironment('CHRONO_HOME_PREVIEW');

void main() {
  late Directory cache;
  Future<void> pumpCalendar(WidgetTester tester, CalendarController state,
      {DateTime Function()? now,
      AgendaController? agenda,
      bool visible = true}) async {
    await tester.pumpWidget(MaterialApp(
        theme: GlassTheme.light,
        home: Scaffold(
            body: TickerMode(
                enabled: visible,
                child: CalendarWidget(
                    autoUpdate: false,
                    cacheDirectory: cache,
                    controller: state,
                    now: now,
                    agenda: agenda)))));
    await tester.pump();
  }

  setUp(() {
    final root = Directory('build/qa-chrono-home')..createSync(recursive: true);
    cache = root.createTempSync('test-holiday-');
  });
  tearDown(() {
    if (cache.existsSync()) cache.deleteSync(recursive: true);
  });
  Future<void> waitForHolidayData(WidgetTester tester) async {
    for (int retry = 0; retry < 120; retry++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
      if (find.text('读取调休数据').evaluate().isEmpty) return;
    }
    fail('节假日缓存未完成加载');
  }

  testWidgets('真实 2026 调休素材、补班和选中日标记可用，切换隔离目录不会复用旧资料', (tester) async {
    final state = CalendarController(initialDate: DateTime(2026, 1, 4));
    addTearDown(state.dispose);
    final synthetic = Directory('${cache.path}/synthetic')..createSync();
    File('${synthetic.path}/2026.json').writeAsStringSync(
        '{"year":2026,"days":[{"date":"2026-01-04","name":"隔离样本","isOffDay":true}]}');
    Future<void> render(Directory dir) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: CalendarWidget(
                  cacheDirectory: dir, controller: state, autoUpdate: false))));
      await waitForHolidayData(tester);
    }

    await render(cache);
    expect(find.text('更新节假日数据'), findsOneWidget);
    expect(find.text('休'), findsNWidgets(3));
    expect(find.text('班'), findsOneWidget);
    expect(find.textContaining('元旦补班'), findsOneWidget);
    await render(synthetic);
    expect(find.text('休'), findsOneWidget);
    expect(find.text('班'), findsNothing);
    expect(find.textContaining('隔离样本休息'), findsOneWidget);
    await render(cache);
    expect(find.textContaining('隔离样本休息'), findsNothing);
    expect(find.textContaining('元旦补班'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('浏览跨多年后重建保留选中日调休资料，外部日期变更仍可更新', (tester) async {
    final state = CalendarController(initialDate: DateTime(2026, 1, 4))
      ..showMonth(DateTime(2035, 2));
    addTearDown(state.dispose);
    for (final year in [2021, 2026]) {
      rootBundle.evict('assets/holidays/$year.json');
      File('${cache.path}/$year.json').writeAsStringSync(
          '{"year":$year,"days":[{"date":"$year-01-04","name":"调休样本$year","isOffDay":false}]}');
    }
    await pumpCalendar(tester, state);
    for (final year in [2026, 2021]) {
      if (year == 2021) state.selectDate(DateTime(2021, 1, 4));
      final result = find.textContaining('调休样本$year补班');
      for (int retry = 0; retry < 60 && result.evaluate().isEmpty; retry++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(result, findsOneWidget);
      expect(state.displayDate, DateTime(2035, 2));
    }
    await tester.tap(find.text('2021年1月4日 周一'));
    await tester.pump();
    expect(state.displayDate, DateTime(2021, 1));
    expect(find.text('班'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('不支持调休的公历年份不会误记自动更新，避免锁住下次检查', (tester) async {
    final state = CalendarController(initialDate: DateTime(9999, 1, 1));
    addTearDown(state.dispose);
    final marker = File('${cache.path}/last-attempt.txt');
    await tester.pumpWidget(MaterialApp(
        home: CalendarWidget(
            cacheDirectory: cache, controller: state, autoUpdate: true)));
    await tester.pump(const Duration(seconds: 11));
    for (int i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump();
    }
    expect(marker.existsSync(), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('日历失去可见性不响应方向键，切回后选中其它日期仍可用', (tester) async {
    final state = CalendarController(initialDate: DateTime(2026, 12, 14));
    addTearDown(state.dispose);
    await pumpCalendar(tester, state);
    await tester.tap(find.text('14'));
    await tester.pump();
    await pumpCalendar(tester, state, visible: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(state.selectedDate, DateTime(2026, 12, 14));
    await pumpCalendar(tester, state);
    await tester.tap(find.text('21'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(state.selectedDate, DateTime(2026, 12, 22));
    expect(tester.takeException(), isNull);
  });

  testWidgets('日历方向键跨月跨年，闰年翻页保持最接近的有效日期', (tester) async {
    final state = CalendarController(initialDate: DateTime(2023, 12, 31));
    addTearDown(state.dispose);
    await pumpCalendar(tester, state);
    await tester.tap(find.text('31'));
    await tester.pump();
    for (final (key, expected) in [
      (LogicalKeyboardKey.arrowRight, DateTime(2024, 1, 1)),
      (LogicalKeyboardKey.arrowDown, DateTime(2024, 1, 8)),
      (LogicalKeyboardKey.arrowUp, DateTime(2024, 1, 1)),
      (LogicalKeyboardKey.end, DateTime(2024, 1, 31)),
      (LogicalKeyboardKey.pageDown, DateTime(2024, 2, 29)),
      (LogicalKeyboardKey.home, DateTime(2024, 2, 1)),
      (LogicalKeyboardKey.pageUp, DateTime(2024, 1, 1)),
      (LogicalKeyboardKey.arrowLeft, DateTime(2023, 12, 31)),
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(state.selectedDate, expected);
      expect(state.displayDate, DateTime(expected.year, expected.month));
    }
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(state.selectedDate, DateTime(2023, 12, 31));
    expect(tester.takeException(), isNull);
  });

  testWidgets('年月边界 1、9999 不越界，跨农历范围时仍有正确公历和日期键', (tester) async {
    final state = CalendarController(initialDate: DateTime(1));
    addTearDown(state.dispose);
    await pumpCalendar(tester, state);
    expect(find.text('1年1月'), findsOneWidget);
    expect(find.textContaining('农历可查 1900 至 2100 年'), findsOneWidget);
    await tester.tap(find.text('1'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pump();
    expect(state.selectedDate, DateTime(1, 1, 1));
    expect(find.textContaining('1 年第 1 周'), findsOneWidget);
    state.jumpTo(DateTime(9999, 12, 31));
    await tester.pump();
    await tester.tap(find.text('31'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(state.selectedDate, DateTime(9999, 12, 31));
    expect(find.text('9999年12月31日 周五'), findsOneWidget);
    for (final date in [DateTime(1900, 1, 1), DateTime(2100, 12, 31)]) {
      state.jumpTo(date);
      await tester.pump();
      expect(find.text('${date.year}年${date.month}月'), findsOneWidget);
      expect(find.textContaining('农历可查 1900 至 2100 年'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('跨日与恢复只跟随今天，不抢走用户翻阅或选中的日期', (tester) async {
    var now = DateTime(2026, 12, 31, 23, 59, 59);
    DateTime read() => now;
    final state = CalendarController(initialDate: now);
    addTearDown(state.dispose);
    await pumpCalendar(tester, state, now: read);
    now = DateTime(2027, 1, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(state.selectedDate, DateTime(2027, 1, 1));
    expect(find.text('今天  ·  2026 年第 53 周'), findsOneWidget);
    await pumpCalendar(tester, state, now: read, visible: false);
    now = DateTime(2027, 1, 2);
    await tester.pump(const Duration(minutes: 3));
    expect(state.selectedDate, DateTime(2027, 1, 1));
    await pumpCalendar(tester, state, now: read);
    expect(state.selectedDate, DateTime(2027, 1, 2));
    state.showMonth(DateTime(2027, 5));
    await tester.pump();
    now = DateTime(2027, 1, 3);
    await tester.pump(const Duration(minutes: 1));
    expect(state.selectedDate, DateTime(2027, 1, 2));
    expect(state.displayDate, DateTime(2027, 5));
    await tester.tap(find.text('2027年1月2日 周六'));
    await tester.pump();
    expect(state.displayDate, DateTime(2027, 1));
    state.jumpTo(DateTime(2027, 1, 18));
    await tester.pump();
    now = DateTime(2027, 1, 4);
    await tester.pump(const Duration(minutes: 1));
    expect(state.selectedDate, DateTime(2027, 1, 18));
    expect(find.text('14 天后  ·  2027 年第 3 周'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('快速跳转年与月，非法输入可恢复，选中日期保留', (tester) async {
    final state = CalendarController(initialDate: DateTime(2026, 12, 14));
    addTearDown(state.dispose);
    await pumpCalendar(tester, state);
    await tester.tap(find.byTooltip('选择年月'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0000');
    await tester.pump();
    expect(find.text('请填 1 至 9999'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '2027');
    await tester.pump();
    await tester.tap(find.byTooltip('下一年'));
    await tester.pump();
    await tester.tap(find.text('2月'));
    await tester.pumpAndSettle();
    expect(state.displayDate, DateTime(2028, 2));
    expect(state.selectedDate, DateTime(2026, 12, 14));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(state.selectedDate, DateTime(2028, 2, 8));
    await tester.tap(find.text('29'));
    await tester.pump();
    expect(state.selectedDate, DateTime(2028, 2, 29));
    expect(tester.takeException(), isNull);
  });

  testWidgets('日程通过实际日格与详情入口联动，不改主控制器日期', (tester) async {
    final date = DateTime(2026, 12, 22);
    final state = CalendarController(initialDate: DateTime(2026, 12, 14));
    addTearDown(state.dispose);
    final agenda = AgendaController.memory();
    addTearDown(agenda.dispose);
    await pumpCalendar(tester, state, agenda: agenda);
    await agenda.add(date, '读冬至手记');
    await tester.pump();
    final mark = find.byKey(const ValueKey('agenda-mark-2026-12-22'));
    expect(mark, findsOneWidget);
    expect(tester.getSize(mark).width, 12);
    await tester.tap(find.text('22'));
    await tester.pump();
    expect(find.text('待办 1'), findsOneWidget);
    expect(tester.widget<Text>(find.text('冬至')).style?.color, Colors.white);
    await tester.tap(find.byTooltip('查看当日日程'));
    await tester.pumpAndSettle();
    expect(find.text('读冬至手记'), findsOneWidget);
    Navigator.of(tester.element(find.text('读冬至手记'))).pop();
    await tester.pumpAndSettle();
    await agenda.toggle(agenda.entries.single.id);
    await tester.pump();
    expect(find.text('已完成 1'), findsOneWidget);
    expect(tester.getSize(mark).width, 5);
    expect(state.selectedDate, date);
    expect(tester.takeException(), isNull);
  });

  testWidgets('不同缩放与六行月份始终显示完整月历，周几和日格对齐', (tester) async {
    final state = CalendarController(initialDate: DateTime(2026, 8, 31));
    addTearDown(state.dispose);
    final agenda = AgendaController.memory();
    addTearDown(agenda.dispose);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final (w, h, dpr, scale) in const [
      (1680, 880, 1.0, 1.0),
      (1120, 680, 1.25, 1.25),
      (840, 560, 1.5, 1.5),
      (806, 474, 1.25, 1.0),
      (760, 406, 1.35, 1.3),
      (420, 720, 1.75, 1.25),
      (381, 420, 1.5, 1.5),
      (320, 500, 2.0, 1.0),
    ]) {
      tester.view.physicalSize = Size(w * dpr, h * dpr);
      tester.view.devicePixelRatio = dpr;
      await tester.pumpWidget(MaterialApp(
          theme: GlassTheme.light,
          home: Builder(
              builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                      body: ClockWorkspace(
                          clock: ClockWidget(
                              now: () => DateTime(2026, 8, 31, 23, 23, 31),
                              use24Hour: false),
                          calendar: CalendarWidget(
                              autoUpdate: false,
                              cacheDirectory: cache,
                              controller: state,
                              agenda: agenda),
                          stopwatch: const SizedBox.shrink(),
                          showStopwatch: false))))));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$w $h $dpr $scale');
      final grid = find
          .descendant(
              of: find.byType(CalendarWidget),
              matching: find.byType(Scrollable))
          .first;
      expect(tester.state<ScrollableState>(grid).position.maxScrollExtent, 0,
          reason: '$w $h $dpr $scale');
      expect(tester.getCenter(find.text('1')).dx,
          closeTo(tester.getCenter(find.text('六')).dx, .51));
      expect(tester.getCenter(find.text('31')).dx,
          closeTo(tester.getCenter(find.text('一')).dx, .51));
      expect(tester.getBottomLeft(find.text('31')).dy,
          lessThan(tester.getTopLeft(find.text('2026年8月31日 周一')).dy));
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('右键与 Shift+F10：只在明确复制时写 ISO 日期，取消、拒绝和当日日程均安全', (tester) async {
    // Deliberately no Scaffold: the actual Windows workspace uses Material.
    final state = CalendarController(initialDate: DateTime(2026, 2, 14));
    final agenda = AgendaController.memory();
    addTearDown(state.dispose);
    addTearDown(agenda.dispose);
    await agenda.add(DateTime(2026, 2, 17), '团圆饭', note: '测试内容不应复制');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final writes = <String>[];
    bool reject = false;
    bool missing = false;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        if (missing) throw MissingPluginException('fixture missing clipboard');
        if (reject) throw PlatformException(code: 'denied');
        writes.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    rootBundle.evict('assets/holidays/2026.json');
    await tester.pumpWidget(MaterialApp(
        theme: GlassTheme.light,
        home: CalendarWidget(
            controller: state,
            agenda: agenda,
            cacheDirectory: cache,
            autoUpdate: false)));
    await waitForHolidayData(tester);
    Future<void> rightClick(String day) async {
      final gesture = await tester.startGesture(
          tester.getCenter(find.text(day)),
          kind: ui.PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('复制日期'), findsOneWidget);
      expect(find.text('当日日程'), findsOneWidget);
    }

    await rightClick('17');
    expect(state.selectedDate, DateTime(2026, 2, 17));
    expect(writes, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('复制日期'), findsNothing);
    expect(find.textContaining('春节休息'), findsOneWidget);
    expect(find.textContaining('春节 · 春节休息'), findsNothing);
    expect(writes, isEmpty);
    await tester.tap(find.text('17'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制日期'));
    await tester.pumpAndSettle();
    expect(writes, ['2026-02-17']);
    expect(find.text('已复制 2026-02-17'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('已复制 2026-02-17'), findsNothing);
    await rightClick('17');
    await tester.tap(find.text('当日日程'));
    await tester.pumpAndSettle();
    expect(find.text('团圆饭'), findsOneWidget);
    Navigator.of(tester.element(find.text('团圆饭'))).pop();
    await tester.pumpAndSettle();
    reject = true;
    await rightClick('28');
    await tester.tap(find.text('复制日期'));
    await tester.pumpAndSettle();
    expect(find.text('复制失败，请稍后重试'), findsOneWidget);
    reject = false;
    missing = true;
    await rightClick('26');
    await tester.tap(find.text('复制日期'));
    await tester.pumpAndSettle();
    expect(find.text('此设备暂不支持复制'), findsOneWidget);
    expect(find.text('已复制 2026-02-26'), findsNothing);
    expect(writes, ['2026-02-17']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('小窗首次可见日历标题，切到秒表无需先滚动才可开始，返回仍能操作月份', (tester) async {
    final state = CalendarController(initialDate: DateTime(2026, 8, 31));
    final stopwatch = StopwatchController();
    addTearDown(state.dispose);
    addTearDown(stopwatch.dispose);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(760, 406);
    tester.view.devicePixelRatio = 1;
    Future<void> show(bool useStopwatch) async {
      await tester.pumpWidget(MaterialApp(
          theme: GlassTheme.light,
          home: Scaffold(
              body: ClockWorkspace(
                  clock: const ClockWidget(),
                  calendar: CalendarWidget(
                      controller: state,
                      autoUpdate: false,
                      cacheDirectory: cache),
                  stopwatch: StopwatchView(controller: stopwatch),
                  showStopwatch: useStopwatch))));
      await tester.pump(const Duration(milliseconds: 300));
    }

    await show(false);
    expect(find.byTooltip('选择年月').hitTestable(), findsOneWidget);
    expect(find.text('开始').hitTestable(), findsNothing);
    await show(true);
    expect(find.text('开始').hitTestable(), findsOneWidget);
    await tester.tap(find.text('开始'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('暂停').hitTestable(), findsOneWidget);
    await show(false);
    expect(find.byTooltip('下个月').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('下个月'));
    await tester.pump();
    expect(state.displayDate, DateTime(2026, 9));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('横窗六行月历：720×474、806×406 以上无需滚动操作日期与日程', (tester) async {
    final state = CalendarController(initialDate: DateTime(2026, 8, 31));
    final agenda = AgendaController.memory();
    final stopwatch = StopwatchController();
    addTearDown(state.dispose);
    addTearDown(agenda.dispose);
    addTearDown(stopwatch.dispose);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final (w, h, dpr, scale) in const [
      (720, 474, 1.25, 1.0),
      (760, 480, 1.5, 1.25),
      (806, 406, 1.25, 1.0),
      (832, 435, 1.75, 1.5),
      (862, 450, 1.5, 1.0),
      (940, 476, 1.5, 1.0),
      (1024, 410, 1.5, 1.5),
      (1200, 421, 1.25, 1.0),
      (806, 406, 2.0, 2.0),
      (720, 474, 1.5, 2.0),
      (1160, 406, 1.25, 2.0),
    ]) {
      tester.view.physicalSize = Size(w * dpr, h * dpr);
      tester.view.devicePixelRatio = dpr;
      await tester.pumpWidget(MaterialApp(
          theme: GlassTheme.light,
          home: Builder(
              builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                      body: ClockWorkspace(
                          clock: const ClockWidget(),
                          calendar: CalendarWidget(
                              controller: state,
                              cacheDirectory: cache,
                              autoUpdate: false,
                              agenda: agenda),
                          stopwatch: StopwatchView(controller: stopwatch),
                          showStopwatch: false))))));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$w×$h');
      expect(find.byTooltip('选择年月').hitTestable(), findsOneWidget,
          reason: '$w×$h');
      expect(find.byTooltip('查看当日日程').hitTestable(), findsOneWidget,
          reason: '$w×$h');
      expect(find.text('31').hitTestable(), findsOneWidget, reason: '$w×$h');
      final scroll = find
          .descendant(
              of: find.byType(CalendarWidget),
              matching: find.byType(Scrollable))
          .first;
      expect(tester.state<ScrollableState>(scroll).position.maxScrollExtent, 0,
          reason: '$w×$h');
      expect(tester.getRect(find.byType(ClockWidget)).right,
          lessThanOrEqualTo(tester.getRect(find.byType(CalendarWidget)).left));
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('隐藏的日历和秒表不接收焦点，父页面隐藏也不能键盘误触', (tester) async {
    final calendarFocus = FocusNode(), stopwatchFocus = FocusNode();
    addTearDown(calendarFocus.dispose);
    addTearDown(stopwatchFocus.dispose);
    Future<void> show({required bool stopwatch, bool visible = true}) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: TickerMode(
                  enabled: visible,
                  child: ClockWorkspace(
                    clock: const SizedBox.shrink(),
                    calendar: TextButton(
                        focusNode: calendarFocus,
                        onPressed: () {},
                        child: const Text('日历')),
                    stopwatch: TextButton(
                        focusNode: stopwatchFocus,
                        onPressed: () {},
                        child: const Text('秒表')),
                    showStopwatch: stopwatch,
                  )))));
      await tester.pump();
    }

    await show(stopwatch: false);
    calendarFocus.requestFocus();
    await tester.pump();
    expect(calendarFocus.hasFocus, isTrue);
    expect(stopwatchFocus.canRequestFocus, isFalse);
    await show(stopwatch: true);
    expect(calendarFocus.hasFocus, isFalse);
    expect(calendarFocus.canRequestFocus, isFalse);
    stopwatchFocus.requestFocus();
    await tester.pump();
    expect(stopwatchFocus.hasFocus, isTrue);
    await show(stopwatch: true, visible: false);
    expect(stopwatchFocus.hasFocus, isFalse);
    expect(stopwatchFocus.canRequestFocus, isFalse);
    expect(calendarFocus.canRequestFocus, isFalse);
    await show(stopwatch: false);
    expect(calendarFocus.canRequestFocus, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('春节补班、休假角标与日期及日程标记在窄月历及两倍字体下不重叠', (tester) async {
    final date = DateTime(2026, 2, 17);
    final state = CalendarController(initialDate: date);
    addTearDown(state.dispose);
    final agenda = AgendaController.memory();
    addTearDown(agenda.dispose);
    await agenda.add(date, '团圆');
    rootBundle.evict('assets/holidays/2026.json');
    Future<void> show(double width, double height, double scale) async {
      await tester.pumpWidget(MaterialApp(
          theme: GlassTheme.light,
          home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                  body: SizedBox(
                      width: width,
                      height: height,
                      child: CalendarWidget(
                          autoUpdate: false,
                          cacheDirectory: cache,
                          agenda: agenda,
                          controller: state))))));
      await tester.pump();
    }

    await show(700, 580, 1);
    await waitForHolidayData(tester);
    expect(find.text('休'), findsNWidgets(9));
    final problems = <String>[];
    for (final width in [270.0, 300.0, 360.0, 390.0, 425.0, 490.0, 645.0]) {
      for (final scale in [1.0, 1.5, 2.0]) {
        await show(width, 430, scale);
        final number = find.text('17');
        final stack =
            find.ancestor(of: number, matching: find.byType(Stack)).first;
        final numRect = tester.getRect(number);
        final badge = tester
            .getRect(find.descendant(of: stack, matching: find.text('休')));
        final festival = tester
            .getRect(find.descendant(of: stack, matching: find.text('春节')));
        final mark = tester
            .getRect(find.byKey(const ValueKey('agenda-mark-2026-02-17')));
        if (numRect.overlaps(badge) ||
            festival.overlaps(badge) ||
            festival.overlaps(mark)) {
          problems
              .add('$width×$scale 日期=$numRect 休=$badge 春节=$festival 日程=$mark');
        }
        expect(tester.takeException(), isNull);
      }
    }
    expect(problems, isEmpty);
  });

  testWidgets('晨昏分层按分钟变化，隐藏时停止刷新，减弱动画兼容', (tester) async {
    var now = DateTime(2026, 12, 31, 23, 59, 59, 860);
    DateTime read() => now;
    Widget clock(bool active) => MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: TickerMode(enabled: active, child: ClockWidget(now: read))));
    ClockDialFacePainter dial() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<ClockDialFacePainter>()
        .single;
    await tester.pumpWidget(clock(true));
    final before = dial();
    expect(before.minuteOfDay, 1439);
    expect(tester.hasRunningAnimations, isFalse);
    now = DateTime(2027, 1, 1);
    await tester.pump(const Duration(milliseconds: 140));
    expect(dial().minuteOfDay, 0);
    expect(dial().shouldRepaint(before), isTrue);
    final next = dial();
    now = DateTime(2027, 1, 1, 0, 0, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(dial().shouldRepaint(next), isFalse);
    await tester.pumpWidget(clock(false));
    now = DateTime(2027, 1, 1, 12);
    await tester.pump(const Duration(minutes: 1));
    expect(dial().minuteOfDay, 0);
    await tester.pumpWidget(clock(true));
    expect(dial().minuteOfDay, 720);
    expect(find.textContaining('今日已过 50%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  if (_capture.isNotEmpty) {
    testWidgets('可选：用内置中文字体复核工作区布局与截图', (tester) async {
      expect(RegExp(r'^[a-z0-9-]+$').hasMatch(_capture), isTrue);
      await tester.runAsync(() async {
        for (final item in {
          'Noto Sans SC': 'assets/fonts/NotoSansSC-VF.ttf',
          'Cascadia Mono': 'assets/fonts/CascadiaMono.ttf',
          'MaterialIcons':
              'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
        }.entries) {
          final font = FontLoader(item.key);
          font.addFont(File(item.value)
              .readAsBytes()
              .then((bytes) => ByteData.sublistView(bytes)));
          await font.load();
        }
      });
      // A prior FakeAsync widget may have been disposed while its prefetched
      // neighbors were still in flight. Give the opt-in capture its own
      // fresh bundle reads rather than retaining another test's future.
      for (int year = 2025; year <= 2027; year++) {
        rootBundle.evict('assets/holidays/$year.json');
      }
      final boundaryKey = GlobalKey();
      for (final (width, height, dpr, hour, month) in const [
        (1266, 617, 1.0, 19, 12),
        (1120, 680, 1.25, 8, 5),
        (840, 560, 1.5, 12, 8),
        (760, 406, 1.0, 6, 12),
        (420, 684, 1.75, 23, 8),
        (1120, 680, 1.0, 18, 12),
        (1024, 588, 1.0, 6, 10),
        (806, 474, 1.5, 17, 1),
        (806, 406, 1.0, 13, 8),
        (720, 474, 1.5, 20, 2),
      ]) {
        final reference = DateTime(2026, month, 14, hour, 17, 30);
        final state = CalendarController(initialDate: reference);
        final agenda = AgendaController.memory();
        await agenda.add(reference, '预览日程');
        await agenda.add(DateTime(2026, month, 22), '第二个标记');
        tester.view.physicalSize = Size(width * dpr, height * dpr);
        tester.view.devicePixelRatio = dpr;
        await tester.pumpWidget(MaterialApp(
          theme: GlassTheme.light,
          home: RepaintBoundary(
              key: boundaryKey,
              child: Material(
                  color: const Color(0xffd2e4f2),
                  child: ClockWorkspace(
                    clock: ClockWidget(now: () => reference),
                    calendar: CalendarWidget(
                        controller: state,
                        autoUpdate: false,
                        cacheDirectory: cache,
                        now: () => reference,
                        agenda: agenda),
                    stopwatch: const SizedBox.shrink(),
                    showStopwatch: false,
                  ))),
        ));
        await waitForHolidayData(tester);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        final dial = find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is ClockDialFacePainter);
        final grid = find
            .descendant(
                of: find.byType(CalendarWidget),
                matching: find.byType(Scrollable))
            .first;
        final boundary =
            tester.renderObject<RenderRepaintBoundary>(find.byKey(boundaryKey));
        final scroll =
            tester.state<ScrollableState>(grid).position.maxScrollExtent;
        debugPrint(
            'CHRONO_HOME ${width}x$height @$dpr face=${tester.getRect(dial)} cal=${tester.getRect(find.byType(CalendarWidget))} first=${tester.getRect(find.text("1"))} last=${tester.getRect(find.text("28"))} scroll=$scroll');
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: dpr);
          try {
            final bytes =
                await image.toByteData(format: ui.ImageByteFormat.png);
            final file = File(
                'build/qa-chrono-home/$_capture-${width}x$height-$hour.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
          } finally {
            image.dispose();
          }
        });
        await tester.pumpWidget(const SizedBox.shrink());
        agenda.dispose();
        state.dispose();
      }
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    });
  }
}
