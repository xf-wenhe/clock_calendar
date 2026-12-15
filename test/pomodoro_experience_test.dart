import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:clock_calendar_app/pomodoro/app_clock.dart';
import 'package:clock_calendar_app/pomodoro/pomodoro_controller.dart';
import 'package:clock_calendar_app/pomodoro/pomodoro_phase.dart';
import 'package:clock_calendar_app/pomodoro/settings_state.dart';
import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:clock_calendar_app/widgets/pomodoro_view.dart';

void main() {
  late TestClock clock;
  late PomodoroController controller;
  setUp(() {
    clock = TestClock(DateTime(2026, 12, 14, 9));
    controller = PomodoroController(clock: clock, autoTick: false);
  });
  tearDown(() => controller.dispose());

  Future<void> mount(WidgetTester t,
      {Size size = const Size(1160, 670),
      double scale = 1,
      double dpr = 1}) async {
    t.view.devicePixelRatio = dpr;
    t.view.physicalSize = size * dpr;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(
      theme: GlassTheme.light,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Scaffold(body: PomodoroView(controller: controller)),
    ));
    await t.pumpAndSettle();
  }

  void runTimer(Duration elapsed) {
    const cadence = Duration(seconds: 30);
    while (elapsed > Duration.zero) {
      final step = elapsed > cadence ? cadence : elapsed;
      clock.advance(step);
      controller.tick();
      elapsed -= step;
    }
  }

  Future<void> press(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('键入任务，快启，暂停，跨页面重开不丢进度，完成后可跳过休息', (t) async {
    await mount(t);
    await t.enterText(find.widgetWithText(TextField, '新任务'), '设计核对');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(controller.tasks.single.title, '设计核对');
    await press(t, find.byTooltip('开始此任务'));
    expect(controller.state.currentTaskName, '设计核对');
    expect(find.byTooltip('开始此任务'), findsNothing);
    runTimer(const Duration(minutes: 5, seconds: 20));
    await t.pump();
    await press(t, find.text('暂停'));
    expect(find.text('19:40'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await mount(t);
    await press(t, find.text('继续'));
    runTimer(const Duration(minutes: 19, seconds: 40));
    await t.pumpAndSettle();
    expect(find.text('已完成 1 / 4 次'), findsOneWidget);
    expect(find.text('25 分钟'), findsOneWidget);
    expect(controller.state.phase, PomodoroPhase.shortBreak);
    await press(t, find.text('跳过休息'));
    expect(controller.state.phase, PomodoroPhase.work);
    expect(find.text('开始'), findsOneWidget);
    expect(find.text('已完成 1 / 4 次'), findsOneWidget);
  });

  testWidgets('长时间挂起提示不纳入统计，重置后完整阶段恢复记录', (t) async {
    await mount(t);
    await press(t, find.text('开始'));
    clock.advance(const Duration(minutes: 24));
    controller.tick();
    await t.pumpAndSettle();
    expect(find.text('01:00'), findsOneWidget);
    const notice = '计时中断超过 1 分钟，本次不计入专注记录。';
    expect(find.text(notice), findsOneWidget);
    await press(t, find.text('重置'));
    expect(find.text(notice), findsNothing);
    await press(t, find.text('开始'));
    runTimer(const Duration(minutes: 25));
    await t.pumpAndSettle();
    expect(find.text('已完成 1 / 4 次'), findsOneWidget);
    expect(find.text('25 分钟'), findsOneWidget);
  });

  testWidgets('长休息明确显示已完成整轮，达标后不会误报本轮零进展', (t) async {
    controller.configure(
        const SettingsState(
          workDurationMinutes: 1,
          sessionsBeforeLongBreak: 1,
          autoStartPomodoros: true,
        ),
        dailyGoal: 1);
    controller.start();
    clock.advance(const Duration(minutes: 1));
    controller.tick();
    await mount(t);
    expect(controller.state.phase, PomodoroPhase.longBreak);
    expect(find.text('已达标 · 1 次'), findsOneWidget);
    expect(find.text('已完成一轮，休息后进入下一轮'), findsOneWidget);
    expect(find.text('本轮已完成 0 / 1 次'), findsNothing);
    expect(find.text('自动轮转计入，长时间中断的阶段除外。'), findsOneWidget);
    await press(t, find.text('开始休息'));
    await press(t, find.text('暂停'));
    await press(t, find.text('继续休息'));
    await press(t, find.text('跳过休息'));
    expect(find.text('本轮已完成 0 / 1 次'), findsOneWidget);
    expect(find.text('已达标 · 1 次'), findsOneWidget);
  });

  testWidgets('Ctrl+Enter 创建并开始，中文输入法组字过程中不抢键，窄窗返回计时位置', (t) async {
    Future<void> quickStart() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
    }

    await mount(t, size: const Size(360, 430));
    final field = find.widgetWithText(TextField, '新任务');
    await press(t, field);
    await t.showKeyboard(field);
    t.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'xue',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3)));
    await t.pumpAndSettle();
    await quickStart();
    expect(controller.tasks, isEmpty);
    await t.enterText(field, '学英语');
    await t.pumpAndSettle();
    expect(t.getBottomLeft(find.text('25:00')).dy, lessThan(0));
    await quickStart();
    expect(controller.tasks.single.title, '学英语');
    expect(controller.state.isRunning, isTrue);
    expect(controller.state.currentTaskName, '学英语');
    expect(t.getTopLeft(find.text('25:00')).dy, greaterThan(0));
    expect(t.getBottomLeft(find.text('25:00')).dy, lessThan(430));
    await press(t, field);
    await t.enterText(field, '复习短语');
    await t.pumpAndSettle();
    expect(find.byTooltip('添加并开始 · Ctrl+Enter'), findsNothing);
    await quickStart();
    expect(controller.state.currentTaskName, '学英语');
    expect(controller.tasks, hasLength(1));
  });

  testWidgets('直接点添加并开始，重置后也可以从已有任务返回计时器', (t) async {
    await mount(t, size: const Size(380, 420));
    final field = find.widgetWithText(TextField, '新任务');
    await press(t, field);
    await t.enterText(field, '整理访谈');
    await t.pumpAndSettle();
    await press(t, find.byTooltip('添加并开始 · Ctrl+Enter'));
    expect(controller.state.isRunning, isTrue);
    expect(t.getTopLeft(find.text('25:00')).dy, greaterThan(0));
    await press(t, find.text('重置'));
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    await press(t, find.byTooltip('开始此任务'));
    expect(controller.state.currentTaskName, '整理访谈');
    expect(t.getTopLeft(find.text('25:00')).dy, greaterThan(0));
    expect(t.takeException(), isNull);
  });

  testWidgets('切换工作区保留编辑弹窗时仍能保存原任务，不访问已卸载的视图', (t) async {
    controller.addTask('初稿');
    final selected = ValueNotifier(true);
    addTearDown(selected.dispose);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ValueListenableBuilder<bool>(
      valueListenable: selected,
      builder: (context, show, _) =>
          show ? PomodoroView(controller: controller) : const SizedBox.shrink(),
    ))));
    await t.pumpAndSettle();
    await press(t, find.byTooltip('任务操作'));
    await press(t, find.text('编辑任务'));
    final editor = find.widgetWithText(TextField, '任务名称');
    await t.enterText(editor, '团队终稿');
    selected.value = false;
    await t.pumpAndSettle();
    await press(t, find.text('保存'));
    expect(t.takeException(), isNull);
    expect(controller.tasks.single.title, '团队终稿');
  });

  testWidgets('查看周趋势、切换日期、取消和确认清空，保留任务及本轮进度', (t) async {
    controller.addTask('复核合同');
    controller.startTask(controller.tasks.single.id);
    runTimer(const Duration(minutes: 25));
    await mount(t);
    await press(t, find.byTooltip('专注记录'));
    expect(find.text('09:25'), findsOneWidget);
    expect(find.text('这 7 天合计 25 分钟'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.text('复核合同')),
        findsOneWidget);
    await press(t, find.byTooltip('上一周'));
    expect(find.text('这 7 天合计 0 分钟'), findsOneWidget);
    await press(t, find.text('回到今天'));
    expect(find.text('09:25'), findsOneWidget);
    await press(t, find.byTooltip('清除专注记录'));
    await press(t, find.text('取消'));
    expect(controller.hasFocusRecords, isTrue);
    await press(t, find.byTooltip('清除专注记录'));
    await press(t, find.text('清除记录'));
    expect(controller.hasFocusRecords, isFalse);
    await press(t, find.text('关闭'));
    expect(controller.tasks.single.title, '复核合同');
    expect(controller.state.completedPomodorosInCycle, 1);
  });

  testWidgets('自动休息与自动专注可独立设置，目标校验，关闭记录后不生成明细', (t) async {
    controller.configure(const SettingsState(autoStartPomodoros: true));
    await mount(t);
    await press(t, find.byTooltip('番茄钟设置'));
    final goal = find.widgetWithText(TextFormField, '每日目标（次）');
    await t.ensureVisible(goal);
    await t.enterText(goal, '25');
    await press(t, find.text('保存'));
    expect(find.text('请输入 1–24'), findsOneWidget);
    await t.enterText(goal, '1');
    await press(t, find.text('保存'));
    expect(controller.dailyGoal, 1);
    expect(controller.settings.autoStartPomodoros, isTrue);
    expect(controller.settings.autoStartBreaks, isFalse);
    await press(t, find.byTooltip('番茄钟设置'));
    await press(t, find.text('在本机记录专注'));
    await press(t, find.text('保存'));
    expect(controller.recordsFocus, isFalse);
    await press(t, find.text('开始'));
    runTimer(const Duration(minutes: 25));
    await t.pumpAndSettle();
    expect(controller.state.totalCompletedPomodoros, 1);
    expect(controller.hasFocusRecords, isFalse);
    expect(find.text('已暂停记录 · 前往设置'), findsOneWidget);
  });

  testWidgets('滚到底后保存，定位首个无效时长；停记不校验已隐藏的目标', (t) async {
    await mount(t, size: const Size(340, 420), scale: 1.4);
    await press(t, find.byTooltip('番茄钟设置'));
    final work = find.widgetWithText(TextFormField, '专注时长（分钟）');
    final goal = find.widgetWithText(TextFormField, '每日目标（次）');
    await t.enterText(work, '0');
    await t.pumpAndSettle();
    await t.ensureVisible(goal);
    await t.pumpAndSettle();
    await t.enterText(goal, '0');
    await t.pumpAndSettle();
    expect(t.getBottomLeft(work).dy, lessThan(12));
    await press(t, find.text('保存'));
    final error = find.text('请输入 1–1440');
    expect(error, findsOneWidget);
    expect(t.getTopLeft(error).dy, greaterThan(10));
    expect(
        t.getBottomLeft(error).dy, lessThan(t.getTopLeft(find.text('保存')).dy));
    await t.enterText(work, '42');
    await t.pumpAndSettle();
    await press(t, find.text('在本机记录专注'));
    await press(t, find.text('保存'));
    expect(controller.settings.workDurationMinutes, 42);
    expect(controller.dailyGoal, 4);
    expect(controller.recordsFocus, isFalse);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('200% 缩放可翻满四周、清除弹窗可取消、返回今天查看明细', (t) async {
    controller.addTask('小屏认真检查' * 12);
    controller.startTask(controller.tasks.single.id);
    runTimer(const Duration(minutes: 25));
    await mount(t, size: const Size(320, 380), scale: 2);
    await press(t, find.byTooltip('专注记录'));
    for (var i = 0; i < 3; i++) {
      await press(t, find.byTooltip('上一周'));
      expect(t.takeException(), isNull);
    }
    expect(find.text('11/17 – 11/23'), findsOneWidget);
    await press(t, find.byTooltip('清除专注记录'));
    await press(t, find.text('取消'));
    expect(controller.hasFocusRecords, isTrue);
    await press(t, find.text('回到今天'));
    expect(find.text('09:25'), findsOneWidget);
    await press(t, find.text('关闭'));
    expect(t.takeException(), isNull);
  });

  testWidgets('删除需要确认，编辑支持回车和空标题保护', (t) async {
    controller.addTask('整理资料');
    await mount(t);
    await press(t, find.byTooltip('任务操作'));
    await press(t, find.text('编辑任务'));
    final editor = find.widgetWithText(TextField, '任务名称');
    await t.enterText(editor, '   ');
    await t.pumpAndSettle();
    expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
            .onPressed,
        isNull);
    await t.enterText(editor, '整理项目资料');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(controller.tasks.single.title, '整理项目资料');
    await press(t, find.byTooltip('任务操作'));
    await press(t, find.text('删除任务'));
    await press(t, find.text('取消'));
    expect(controller.tasks, hasLength(1));
    await press(t, find.byTooltip('任务操作'));
    await press(t, find.text('删除任务'));
    await press(t, find.text('删除'));
    expect(controller.tasks, isEmpty);
  });

  for (final matrix in [
    (320.0, 380.0, 2.0, 1.0),
    (420.0, 340.0, 1.5, 1.25),
    (760.0, 390.0, 1.5, 1.5),
    (960.0, 440.0, 2.0, 1.75),
    (1220.0, 650.0, 1.0, 2.0)
  ]) {
    testWidgets(
        '尺寸 ${matrix.$1} × ${matrix.$2}，字号 ${matrix.$3}，DPI ${matrix.$4}，无溢出、能滚动并打开明细/设置',
        (t) async {
      controller.configure(const SettingsState(
          workDurationMinutes: 1440, sessionsBeforeLongBreak: 20));
      controller.addTask('专注写作' * 20);
      controller.selectTask(controller.tasks.single.id);
      await mount(t,
          size: Size(matrix.$1, matrix.$2), scale: matrix.$3, dpr: matrix.$4);
      expect(t.takeException(), isNull);
      expect(find.text('1440:00'), findsOneWidget);
      await press(t, find.text('开始'));
      await press(t, find.text('暂停'));
      await press(t, find.byTooltip('专注记录'));
      expect(t.takeException(), isNull);
      await press(t, find.text('关闭'));
      await press(t, find.byTooltip('番茄钟设置'));
      expect(t.takeException(), isNull);
      await press(t, find.text('取消'));
      expect(t.takeException(), isNull);
    });
  }
}
