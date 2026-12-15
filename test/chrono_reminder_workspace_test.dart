import 'dart:convert';
import 'dart:io';

import 'package:clock_calendar_app/main.dart';
import 'package:clock_calendar_app/services/sound_controller.dart';
import 'package:clock_calendar_app/services/window_preferences.dart';
import 'package:clock_calendar_app/widgets/alarm_reminder.dart';
import 'package:clock_calendar_app/widgets/alarm_view.dart';
import 'package:clock_calendar_app/widgets/countdown_view.dart';
import 'package:clock_calendar_app/widgets/pomodoro_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _AudioTrace implements SoundBackend {
  final actions = <String>[];

  @override
  Future<void> play(String id, double volume, {required bool loop}) async {
    actions.add(loop ? 'alarm' : 'notice');
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> stop() async => actions.add('stop');

  @override
  Future<void> dispose() async {}
}

Future<void> _ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _paint(tester);
}

Future<void> _paint(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 340));
  await tester.pump();
}

Map<String, dynamic> _due(List<String> names) {
  final now = DateTime.now().subtract(const Duration(seconds: 1));
  return {
    'alarms': [
      for (var i = 0; i < names.length; i++)
        {
          'id': 'fixture-reminder-$i',
          'name': names[i],
          'repeat': 'once',
          'hour': now.hour,
          'minute': now.minute,
          'weekdays': <int>[],
          'enabled': true,
          'nextFireAt': now.toIso8601String(),
        }
    ],
    'snoozes': <Object>[]
  };
}

Future<Directory> _workspace(WidgetTester tester, _AudioTrace audio,
    {List<String>? alarms,
    bool muted = false,
    bool mini = false,
    Object? Function(MethodCall)? extraWindowCall}) async {
  tester.view.physicalSize = const Size(1050, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  const windows = MethodChannel('window_manager');
  const tray = MethodChannel('tray_manager');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(windows, (call) async {
    extraWindowCall?.call(call);
    if (call.method == 'isVisible') return true;
    if (call.method == 'isMinimized') return false;
    return null;
  });
  messenger.setMockMethodCallHandler(tray, (call) async => null);
  addTearDown(() {
    messenger.setMockMethodCallHandler(windows, null);
    messenger.setMockMethodCallHandler(tray, null);
  });
  final dir = Directory.systemTemp.createTempSync('chrono-reminder-widget-');
  final profile = Directory('${dir.path}/clock_calendar_app')..createSync();
  if (alarms != null) {
    File('${profile.path}/alarms.json')
        .writeAsStringSync(jsonEncode(_due(alarms)));
    File('${profile.path}/sound.json').writeAsStringSync(
        jsonEncode({'sound': 'wood', 'volume': .5, 'muted': muted}));
  }
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await dir.delete(recursive: true);
    });
  });
  await tester.pumpWidget(ClockCalendarApp(
      dataDirectory: dir,
      soundBackend: audio,
      initialWindowPreferences: WindowPreferences(
          holidayAutoUpdate: false, mini: mini, capsule: mini)));
  for (var attempt = 0; attempt < 36; attempt++) {
    await tester.pump(const Duration(milliseconds: 18));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 7)));
  }
  await _paint(tester);
  return profile;
}

void main() {
  testWidgets(
      'a real alarm preempts ordinary timer UI, never stacks or overlaps',
      (tester) async {
    final audio = _AudioTrace();
    await _workspace(tester, audio);
    await _ctrl(tester, LogicalKeyboardKey.digit4);
    final countdown =
        tester.widget<CountdownView>(find.byType(CountdownView)).controller;
    await _ctrl(tester, LogicalKeyboardKey.digit5);
    final focus =
        tester.widget<PomodoroView>(find.byType(PomodoroView)).controller;
    await _ctrl(tester, LogicalKeyboardKey.digit3);
    final alarms = tester.widget<AlarmView>(find.byType(AlarmView)).controller;

    countdown.onComplete!.call();
    await _paint(tester);
    expect(find.text('倒计时结束'), findsOneWidget);
    expect(audio.actions, ['notice']);

    final staleButton =
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, '知道了'));
    focus.onCompleted!.call();
    focus.onCompleted!.call();
    alarms.restore(_due(['合成闹钟 A', '合成闹钟 B']));
    await _paint(tester);
    expect(find.byType(AlertDialog, skipOffstage: false), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AlarmReminder),
            matching: find.textContaining('合成闹钟 A')),
        findsOneWidget);
    expect(audio.actions, ['notice', 'stop', 'alarm']);
    staleButton.onPressed!.call();
    await _paint(tester);
    expect(
        find.descendant(
            of: find.byType(AlarmReminder),
            matching: find.textContaining('合成闹钟 A')),
        findsOneWidget);
    expect(alarms.queue, hasLength(2));

    await tester.tap(find.text('贪睡 9 分钟'));
    await _paint(tester);
    expect(
        find.descendant(
            of: find.byType(AlarmReminder),
            matching: find.textContaining('合成闹钟 B')),
        findsOneWidget);
    expect(audio.actions, ['notice', 'stop', 'alarm', 'stop', 'alarm']);
    await tester.tap(find.text('停止'));
    await _paint(tester);
    expect(find.text('倒计时结束'), findsOneWidget);
    // The first notice was already sounded; restoring its visual ticket
    // cannot start it again.
    expect(audio.actions, ['notice', 'stop', 'alarm', 'stop', 'alarm', 'stop']);
    await tester.tap(find.text('知道了'));
    await _paint(tester);
    expect(find.text('有 2 个专注或休息阶段已结束。'), findsOneWidget);
    expect(audio.actions.last, 'notice');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _paint(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(audio.actions.last, 'stop');
    expect(tester.takeException(), isNull);
  });

  testWidgets('ordinary notice lets another dialog finish before it is shown',
      (tester) async {
    final audio = _AudioTrace();
    await _workspace(tester, audio);
    await _ctrl(tester, LogicalKeyboardKey.digit4);
    final countdown =
        tester.widget<CountdownView>(find.byType(CountdownView)).controller;
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await _paint(tester);
    expect(find.text('欢迎使用 CHRONO'), findsOneWidget);
    countdown.onComplete!.call();
    await _paint(tester);
    expect(find.text('倒计时结束'), findsNothing);
    expect(audio.actions, isEmpty);
    await tester.tap(find.text('知道了'));
    await _paint(tester);
    await _paint(tester);
    expect(find.text('倒计时结束'), findsOneWidget);
    expect(audio.actions, ['notice']);
    await tester.tap(find.text('知道了'));
    await _paint(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'a temporary native capsule expand error is retried only once on success',
      (tester) async {
    final audio = _AudioTrace();
    var expands = 0;
    await _workspace(tester, audio, alarms: ['胶囊到期'], muted: true, mini: true,
        extraWindowCall: (call) {
      if (call.method == 'setTitleBarStyle' && ++expands == 1) {
        throw PlatformException(code: 'synthetic-first-expand');
      }
      return null;
    });
    for (var attempt = 0; attempt < 9; attempt++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(expands, 2);
    expect(find.byType(AlarmReminder), findsOneWidget);
    expect(audio.actions, isNot(contains('alarm')));
    await tester.tap(find.text('停止'));
    await _paint(tester);
    expect(expands, 2);
    expect(find.byType(AlarmReminder), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('due alarm at startup obeys saved mute before showing',
      (tester) async {
    final audio = _AudioTrace();
    await _workspace(tester, audio, alarms: ['静音检查'], muted: true);
    expect(find.byType(AlarmReminder), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AlarmReminder),
            matching: find.textContaining('静音检查')),
        findsOneWidget);
    expect(audio.actions.where((action) => action == 'alarm'), isEmpty);
    await tester.tap(find.text('停止'));
    await _paint(tester);
    expect(find.byType(AlarmReminder), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
