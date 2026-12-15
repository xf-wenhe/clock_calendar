import 'dart:async';
import 'dart:convert';

import 'package:clock_calendar_app/pomodoro/app_clock.dart';
import 'package:clock_calendar_app/pomodoro/focus_summary.dart';
import 'package:clock_calendar_app/pomodoro/pomodoro_controller.dart';
import 'package:clock_calendar_app/pomodoro/pomodoro_history.dart';
import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:clock_calendar_app/widgets/pomodoro_history_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const daily = '复制当天摘要';
  const weekly = '复制这 7 天';
  const todayText = '2027-01-02｜已记录 2 个专注阶段，合计 50 分钟。';
  const weekText = '2026-12-27 至 2027-01-02｜已记录 3 个专注阶段，合计 1 小时 55 分钟。';
  const privateTitle = '小林的客户清单（保密）';
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late TestClock clock;
  late PomodoroController controller;
  final writes = <String>[];
  final reads = <String>[];
  Completer<void>? pending;
  Exception? failure;

  setUp(() {
    clock = TestClock(DateTime(2027, 1, 2, 12));
    controller = PomodoroController(clock: clock, autoTick: false);
    writes.clear();
    reads.clear();
    pending = null;
    failure = null;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map)['text'] as String);
        if (failure != null) throw failure!;
        if (pending != null) await pending!.future;
      } else if (call.method == 'Clipboard.getData') {
        reads.add(call.method);
      }
      return null;
    });
  });
  tearDown(() {
    if (pending != null && !pending!.isCompleted) pending!.complete();
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    controller.dispose();
    expect(reads, isEmpty);
  });

  void populate({bool paused = false, int? sessions}) {
    controller.addTask(privateTitle);
    final id = controller.tasks.single.id;
    final history = PomodoroHistory();
    if (sessions == null) {
      history.complete(
          DateTime(2026, 12, 26, 20), const Duration(minutes: 20), id);
      history.complete(
          DateTime(2026, 12, 31, 23), const Duration(minutes: 65), id);
      history.complete(
          DateTime(2027, 1, 2, 0, 5), const Duration(minutes: 25), id);
      history.complete(
          DateTime(2027, 1, 2, 9), const Duration(minutes: 25), id);
    } else {
      for (var i = 0; i < sessions; i++) {
        history.complete(
            DateTime(2027, 1, 2, 8, i), const Duration(minutes: 1), id);
      }
    }
    history.setPreferences(goal: 4, enabled: !paused);
    final data = controller.snapshot();
    (data['state'] as Map)['completed'] = sessions ?? 4;
    controller.restore({...data, 'focusHistoryV1': history.encode()});
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  bool enabled(WidgetTester t, String label) =>
      t
          .widget<OutlinedButton>(find.ancestor(
              of: find.text(label),
              matching: find.byWidgetPredicate((w) => w is OutlinedButton)))
          .onPressed !=
      null;

  Future<void> open(WidgetTester t,
      {Size size = const Size(900, 640), double scale = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(MaterialApp(
        theme: GlassTheme.light,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: Material(
            child: SingleChildScrollView(
                child: PomodoroToday(
                    controller: controller, onSettings: () {})))));
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('专注记录'));
  }

  test('只用连续的单日或七日汇总，保留毫秒和跨 24 小时总量', () {
    final date = controller.today;
    final record = FocusDay(date,
        count: 3,
        duration:
            const Duration(hours: 27, minutes: 5, seconds: 2, milliseconds: 4));
    expect(focusSummary([record], today: date),
        '2027-01-02｜已记录 3 个专注阶段，合计 27 小时 5 分钟 2.004 秒。');
    expect(focusDurationLabel(const Duration(milliseconds: 1)), '0.001 秒');
    expect(focusDurationLabel(const Duration(seconds: 59)), '59 秒');
    expect(focusDurationLabel(const Duration(hours: 1)), '1 小时');
    expect(focusSummary([FocusDay(date)], today: date), isNull);
    expect(focusSummary([], today: date), isNull);
    expect(
        focusSummary([record], today: date.subtract(const Duration(days: 1))),
        isNull);
    expect(focusSummary(List.filled(7, record), today: date), isNull);
  });

  testWidgets('选中日期和翻页的跨年七日摘要不包含姓名、任务 ID、明细或未选日期', (t) async {
    populate();
    final snapshot = jsonEncode(controller.snapshot());
    await open(t);
    expect(find.text(privateTitle), findsNWidgets(2));
    expect(find.text('为保护隐私，摘要不含任务名称。'), findsOneWidget);
    expect(writes, isEmpty);
    await tap(t, find.text(daily));
    expect(writes, [todayText]);
    expect(find.text('已复制当天摘要'), findsOneWidget);
    await tap(t, find.text(weekly));
    expect(writes.last, weekText);
    expect(find.text('已复制这 7 天的摘要'), findsOneWidget);
    await tap(
        t,
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byTooltip('12 月 31 日，1 次，1 小时 5 分钟')));
    expect(find.textContaining('已复制'), findsNothing);
    await tap(t, find.text(daily));
    expect(writes.last, '2026-12-31｜已记录 1 个专注阶段，合计 1 小时 5 分钟。');
    await tap(t, find.byTooltip('上一周'));
    expect(enabled(t, daily), false);
    expect(enabled(t, weekly), true);
    await tap(t, find.text(weekly));
    expect(writes.last, '2026-12-20 至 2026-12-26｜已记录 1 个专注阶段，合计 20 分钟。');
    expect(writes, hasLength(4));
    expect(writes.join(), isNot(contains(controller.tasks.single.id)));
    expect(writes.join(), isNot(contains(privateTitle)));
    await tap(t, find.text('回到今天'));
    await tap(t, find.text('关闭'));
    expect(jsonEncode(controller.snapshot()), snapshot);
  });

  testWidgets('暂停记录仍能复制。明细已截断用总量，清除后两个空范围均禁用', (t) async {
    populate(paused: true, sessions: 53);
    await open(t);
    expect(controller.recordsFocus, false);
    expect(controller.focusEntries(controller.today), hasLength(48));
    await tap(t, find.text(daily));
    expect(writes.single, '2027-01-02｜已记录 53 个专注阶段，合计 53 分钟。');
    await tap(t, find.byTooltip('清除专注记录'));
    await tap(t, find.text('清除记录'));
    expect(enabled(t, daily), false);
    expect(enabled(t, weekly), false);
    expect(find.textContaining('已复制'), findsNothing);
    expect(writes, hasLength(1));
  });

  testWidgets('休眠补算不产生摘要，不触碰剪贴板', (t) async {
    controller.start();
    clock.advance(const Duration(minutes: 25));
    controller.tick();
    await open(t);
    expect(enabled(t, daily), false);
    expect(enabled(t, weekly), false);
    expect(writes, isEmpty);
  });

  testWidgets('拒绝或缺失剪贴板可手选文本和重试，成功提示自动清除', (t) async {
    populate();
    await open(t);
    for (final error in [
      PlatformException(code: 'denied'),
      MissingPluginException()
    ]) {
      failure = error;
      await tap(t, find.text(daily));
      expect(find.textContaining('复制失败'), findsOneWidget);
      expect(t.widget<SelectableText>(find.byType(SelectableText)).data,
          todayText);
      expect(enabled(t, weekly), true);
      expect(t.takeException(), isNull);
    }
    failure = null;
    await tap(t, find.text(weekly));
    expect(find.byType(SelectableText), findsNothing);
    expect(find.text('已复制这 7 天的摘要'), findsOneWidget);
    expect(writes, [todayText, todayText, weekText]);
    await t.pump(const Duration(seconds: 4));
    expect(find.textContaining('已复制'), findsNothing);
  });

  testWidgets('连点和跨弹窗共用写锁，迟到结果不串到别的日期或新窗口', (t) async {
    populate();
    await open(t);
    pending = Completer<void>();
    await tap(t, find.text(daily));
    expect(enabled(t, weekly), false);
    await tap(t, find.text(weekly));
    await tap(t, find.byTooltip('上一周'));
    pending!.complete();
    await t.pumpAndSettle();
    expect(find.textContaining('已复制'), findsNothing);
    expect(writes, [todayText]);
    pending = Completer<void>();
    await tap(t, find.text(weekly));
    await tap(t, find.text('关闭'));
    await tap(t, find.byTooltip('专注记录'));
    expect(enabled(t, weekly), false);
    pending!.complete();
    await t.pumpAndSettle();
    expect(find.textContaining('已复制'), findsNothing);
    expect(enabled(t, daily), true);
    expect(writes, hasLength(2));
    expect(t.takeException(), isNull);
  });

  testWidgets('Tab 不复制，Enter 只写一次，计时轮询不重放', (t) async {
    populate();
    await open(t);
    final button = find.text(daily);
    for (var i = 0; i < 18 && !Focus.of(t.element(button)).hasFocus; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
    }
    expect(Focus.of(t.element(button)).hasFocus, true);
    expect(writes, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    controller.start();
    clock.advance(const Duration(seconds: 1));
    controller.tick();
    await t.pumpAndSettle();
    expect(writes, [todayText]);
    expect(find.text('已复制当天摘要'), findsOneWidget);
    await tap(t, find.text('关闭'));
  });

  for (final size in [const Size(320, 380), const Size(1180, 710)]) {
    testWidgets('尺寸 $size：复制提示和手选失败文本可滚动，无布局溢出', (t) async {
      populate();
      await open(t, size: size, scale: size.width < 400 ? 2 : 1);
      await tap(t, find.text(daily));
      failure = PlatformException(code: 'denied');
      await tap(t, find.text(weekly));
      expect(
          t.widget<SelectableText>(find.byType(SelectableText)).data, weekText);
      expect(writes, [todayText, weekText]);
      await t.ensureVisible(find.byType(SelectableText));
      await t.pumpAndSettle();
      await tap(t, find.text('关闭'));
      expect(t.takeException(), isNull);
    });
  }
}
