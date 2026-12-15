import 'dart:io';

import 'package:clock_calendar_app/main.dart';
import 'package:clock_calendar_app/services/tray_timer_status.dart';
import 'package:clock_calendar_app/services/window_preferences.dart';
import 'package:clock_calendar_app/widgets/countdown_view.dart';
import 'package:clock_calendar_app/widgets/pomodoro_view.dart';
import 'package:clock_calendar_app/widgets/stopwatch_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:window_manager/window_manager.dart';

const _trayChannel = MethodChannel('tray_manager');
const _windowChannel = MethodChannel('window_manager');

Future<void> _choose(WidgetTester tester, LogicalKeyboardKey digit) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(digit);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

Future<void> _show(
  WidgetTester tester, {
  required List<String> values,
  required List<String> methods,
  bool available = true,
  bool rejectTip = false,
  bool closeToTray = false,
  List<String>? windowCalls,
}) async {
  tester.view.physicalSize = const Size(1120, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final config = Directory.systemTemp.createTempSync('chrono-tray-workspace-');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_trayChannel, (call) async {
    methods.add(call.method);
    if (!available && call.method == 'setIcon') {
      throw PlatformException(code: 'synthetic-no-tray');
    }
    if (call.method == 'setToolTip') {
      if (rejectTip) throw PlatformException(code: 'synthetic-no-tooltip');
      values.add((call.arguments as Map)['toolTip'] as String);
    }
    return null;
  });
  messenger.setMockMethodCallHandler(_windowChannel, (call) async {
    windowCalls?.add(call.method);
    if (call.method == 'getBounds') {
      return {'x': 30.0, 'y': 25.0, 'width': 1120.0, 'height': 760.0};
    }
    if (call.method == 'isVisible') return true;
    if (call.method == 'isMinimized') return false;
    return null;
  });
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    messenger.setMockMethodCallHandler(_trayChannel, null);
    messenger.setMockMethodCallHandler(_windowChannel, null);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await config.delete(recursive: true);
    });
  });
  await tester.pumpWidget(ClockCalendarApp(
    dataDirectory: config,
    initialWindowPreferences:
        WindowPreferences(holidayAutoUpdate: false, closeToTray: closeToTray),
  ));
  for (var i = 0; i < 35; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 7)));
  }
}

void main() {
  testWidgets('托盘在最小化时汇总真实计时状态，不传任务名称，退出后无晚到写入', (tester) async {
    final values = <String>[];
    final methods = <String>[];
    await _show(tester, values: values, methods: methods);
    expect(values, [TrayTimerSnapshot.idleText]);
    expect(methods,
        containsAllInOrder(['setIcon', 'setContextMenu', 'setToolTip']));

    await _choose(tester, LogicalKeyboardKey.digit4);
    final countdown =
        tester.widget<CountdownView>(find.byType(CountdownView)).controller;
    await _choose(tester, LogicalKeyboardKey.digit2);
    final stopwatch =
        tester.widget<StopwatchView>(find.byType(StopwatchView)).controller;
    await _choose(tester, LogicalKeyboardKey.digit5);
    final focus =
        tester.widget<PomodoroView>(find.byType(PomodoroView)).controller;
    windowManager.listeners.single.onWindowMinimize();
    await tester.pump();

    countdown.setDuration(900000);
    countdown.start();
    await tester.pump();
    countdown.pause();
    await tester.pump();
    stopwatch.start();
    focus.addTask('仅用于测试的私密名称', andStart: true);
    await tester.pump();
    await tester.pump();
    final last = values.last;
    expect(last, contains('倒计时 15:00（暂停）'));
    expect(last, contains('秒表 00:00'));
    expect(last, contains('专注 25:00'));
    expect(values.join(), isNot(contains('仅用于测试的私密名称')));

    focus.reset();
    stopwatch.reset();
    countdown.reset();
    await tester.pump();
    await tester.pump();
    expect(values.last, TrayTimerSnapshot.idleText);
    final count = values.length;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 12));
    expect(methods.last, 'destroy');
    expect(values.length, count);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('托盘提示被拒绝仍保留可用菜单与关闭到托盘', (tester) async {
    final values = <String>[];
    final methods = <String>[];
    final windowCalls = <String>[];
    await _show(tester,
        values: values,
        methods: methods,
        rejectTip: true,
        closeToTray: true,
        windowCalls: windowCalls);
    expect(methods,
        containsAllInOrder(['setIcon', 'setContextMenu', 'setToolTip']));
    expect(values, isEmpty);
    await _choose(tester, LogicalKeyboardKey.digit2);
    final stopwatch =
        tester.widget<StopwatchView>(find.byType(StopwatchView)).controller;
    stopwatch.start();
    windowManager.listeners.single.onWindowClose();
    for (var i = 0; i < 34 && !windowCalls.contains('hide'); i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 7)));
    }
    expect(windowCalls, contains('hide'));
    expect(windowCalls, isNot(contains('destroy')));
    expect(methods.where((item) => item == 'setToolTip'), hasLength(1));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('无法初始化托盘时仍可启动秒表，且不尝试发布提示', (tester) async {
    final values = <String>[];
    final methods = <String>[];
    await _show(tester, values: values, methods: methods, available: false);
    await _choose(tester, LogicalKeyboardKey.digit2);
    final stopwatch =
        tester.widget<StopwatchView>(find.byType(StopwatchView)).controller;
    stopwatch.start();
    await tester.pump(const Duration(seconds: 6));
    expect(values, isEmpty);
    expect(methods, ['setIcon']);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
