import 'dart:convert';
import 'dart:io';

import 'package:clock_calendar_app/main.dart';
import 'package:clock_calendar_app/services/window_preferences.dart';
import 'package:clock_calendar_app/widgets/calendar_widget.dart';
import 'package:clock_calendar_app/widgets/clock_widget.dart';
import 'package:clock_calendar_app/widgets/chrono_commands.dart';
import 'package:clock_calendar_app/widgets/countdown_view.dart';
import 'package:clock_calendar_app/widgets/stopwatch_view.dart';
import 'package:clock_calendar_app/widgets/timer_capsule.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:window_manager/window_manager.dart';

const _query = ValueKey('chrono-command-query');

ChronoCommand _option(String name, String keywords, VoidCallback callback) =>
    ChronoCommand(
      title: name,
      subtitle: '打开窗口',
      keywords: keywords,
      icon: Icons.arrow_forward_rounded,
      invoke: callback,
    );

Future<void> _ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<Directory> _prepare(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1120, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final temporary =
      Directory.systemTemp.createTempSync('chrono-workspace-widget-');
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await temporary.delete(recursive: true);
    });
  });
  return temporary;
}

Future<void> _openWorkspace(WidgetTester tester, Directory directory) async {
  await tester.pumpWidget(ClockCalendarApp(
      dataDirectory: directory,
      initialWindowPreferences:
          const WindowPreferences(holidayAutoUpdate: false)));
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 180)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('快捷面板从选中日打开假期工具，只在点结果后跳日', (tester) async {
    final directory = await _prepare(tester);
    await _openWorkspace(tester, directory);
    DateTime? selected() => tester
        .widget<CalendarWidget>(find.byType(CalendarWidget))
        .controller
        ?.selectedDate;

    Future<void> command(String input) async {
      await _ctrl(tester, LogicalKeyboardKey.keyK);
      await tester.enterText(find.byKey(_query), input);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
    }

    await command('2026-12-14');
    expect(selected(), DateTime(2026, 12, 14));

    final window = find.byKey(const Key('chrono-holiday-tools'));
    final off = find.byKey(const Key('holiday-open-off'));
    await command('下次放假');
    expect(window, findsOneWidget);
    expect(selected(), DateTime(2026, 12, 14));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 330));
    expect(window, findsNothing);
    expect(selected(), DateTime(2026, 12, 14));

    await command('补班');
    expect(window, findsOneWidget);
    for (var i = 0; i < 25 && off.evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(off, findsOneWidget);
    expect(find.textContaining('元旦'), findsWidgets);
    await tester.ensureVisible(off);
    await tester.tap(off);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 330));
    expect(window, findsNothing);
    expect(selected(), DateTime(2027, 1, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('从快捷面板打开日期计算，输入不会导航，按按钮才带到目标日', (tester) async {
    final directory = await _prepare(tester);
    await _openWorkspace(tester, directory);
    await _ctrl(tester, LogicalKeyboardKey.keyK);
    await tester.enterText(find.byKey(_query), '2028-02-29');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await _ctrl(tester, LogicalKeyboardKey.digit2);
    expect(find.byType(StopwatchView), findsOneWidget);

    await _ctrl(tester, LogicalKeyboardKey.keyK);
    await tester.enterText(find.byKey(_query), 'date calculator');
    await tester.pump();
    expect(find.text('日期计算'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final start = find.byKey(const ValueKey('dates-start'));
    final target = find.byKey(const ValueKey('dates-target'));
    final go = find.byKey(const ValueKey('dates-open-calendar'));
    expect(tester.widget<TextField>(start).controller?.text, '2028-02-29');
    expect(tester.widget<TextField>(target).controller?.text, '2028-03-01');
    await tester.enterText(target, '2028-02-28');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(go, findsOneWidget);
    expect(find.byType(StopwatchView), findsOneWidget);
    await tester.ensureVisible(go);
    await tester.tap(go);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(go, findsNothing);
    final calendar = tester.widget<CalendarWidget>(find.byType(CalendarWidget));
    expect(calendar.controller?.selectedDate, DateTime(2028, 2, 28));
    expect(find.byType(StopwatchView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄窗更多功能可以打开日期工具与指南，取消不更改日期', (tester) async {
    final directory = await _prepare(tester);
    tester.view.physicalSize = const Size(760, 530);
    await _openWorkspace(tester, directory);
    DateTime? selected() => tester
        .widget<CalendarWidget>(find.byType(CalendarWidget))
        .controller
        ?.selectedDate;
    final before = selected();
    Future<void> choose(String caption) async {
      await tester.tap(find.byTooltip('更多功能'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final row = find.text(caption).hitTestable();
      await tester.tap(row);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }

    await choose('日期计算');
    final target = find.byKey(const ValueKey('dates-target'));
    expect(target, findsOneWidget);
    await tester.enterText(target, '2036-02-29');
    await tester.pump();
    await tester.tap(find.byTooltip('关闭日期计算'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(target, findsNothing);
    expect(selected(), before);
    await choose('快速上手');
    expect(find.text('欢迎使用 CHRONO'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Search matches names, pinyin and multiple terms in a stable order', () {
    final timer = _option('倒计时', 'daojishi timer primary', () {});
    final quick = _option('5 分钟倒计时', 'daojishi timer quick', () {});
    final agenda = _option('日程', 'richeng agenda', () {});
    final all = [quick, timer, agenda];
    expect(matchChronoCommands(all, '倒计时'), [timer, quick]);
    expect(matchChronoCommands(all, ' DaOjIsHi   QUICK '), [quick]);
    expect(matchChronoCommands(all, 'agenda'), [agenda]);
    expect(matchChronoCommands(all, 'today'), isEmpty);
    expect(matchChronoCommands(all, ' '), all);
  });

  test('Civil-date command validates leap days and refuses normalised overflow',
      () {
    expect(parseChronoDate('2028-02-29'), DateTime(2028, 2, 29));
    expect(parseChronoDate(' 2000年 2月 29日 '), DateTime(2000, 2, 29));
    expect(parseChronoDate('2099/12/1'), DateTime(2099, 12, 1));
    for (final input in [
      '2027-02-29',
      '1900-02-29',
      '2025-12-00',
      '2025-13-01',
      '2025-6',
      '2025-06-01 start',
      '0001-01-01',
      '2101-01-01',
    ]) {
      expect(parseChronoDate(input), isNull, reason: input);
    }
  });

  testWidgets(
      'Arrows and Enter choose one explicit result; close never runs it',
      (tester) async {
    final events = <int>[];
    await tester.pumpWidget(MaterialApp(
        home: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          final command = await showChronoCommands(context, commands: [
            _option('甲指令', 'task', () => events.add(1)),
            _option('乙指令', 'task', () => events.add(2)),
          ]);
          command?.invoke();
        },
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(_query), 'task');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(events, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final option =
        tester.widget<ListTile>(find.widgetWithText(ListTile, '乙指令'));
    expect(option.selected, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(_query), findsNothing);
    expect(events, [2]);
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(_query), 'nothing matches');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(_query), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(_query), findsNothing);
    expect(events, [2]);
  });

  testWidgets(
      'Workspace shortcuts open the timer, help and typed date in the calendar',
      (tester) async {
    final directory = await _prepare(tester);
    await _openWorkspace(tester, directory);
    await _ctrl(tester, LogicalKeyboardKey.digit4);
    expect(find.byType(CountdownView), findsOneWidget);
    await _ctrl(tester, LogicalKeyboardKey.keyK);
    expect(find.byKey(_query), findsOneWidget);
    await tester.enterText(find.byKey(_query), '2028年2月29日');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final calendar = tester.widget<CalendarWidget>(find.byType(CalendarWidget));
    expect(calendar.controller?.selectedDate, DateTime(2028, 2, 29));
    expect(calendar.controller?.displayDate.month, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('欢迎使用 CHRONO'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await _ctrl(tester, LogicalKeyboardKey.keyN);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('chrono-agenda-dialog')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Ordinary native close saves current dimensions and flushes once before destroy',
      (tester) async {
    final directory = await _prepare(tester);
    const windowChannel = MethodChannel('window_manager');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    var width = 1120.0;
    Map<Object?, Object?>? savedAtDestroy;
    messenger.setMockMethodCallHandler(windowChannel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'getBounds':
          return {'x': 15.0, 'y': 25.0, 'width': width, 'height': 760.0};
        case 'setPreventClose':
          calls.add('prevent=${(call.arguments as Map)['isPreventClose']}');
          return null;
        case 'destroy':
          final file = File('${directory.path}/clock_calendar_app/window.json');
          if (file.existsSync()) {
            savedAtDestroy = jsonDecode(file.readAsStringSync()) as Map;
          }
          return null;
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(windowChannel, null));
    await _openWorkspace(tester, directory);
    expect(calls, contains('prevent=true'));
    expect(calls, isNot(contains('prevent=false')));
    width = 1234;
    final listener = windowManager.listeners.single;
    listener.onWindowClose();
    listener.onWindowClose();
    // Flutter's desktop callbacks are asynchronous; alternate real I/O with
    // frames so the initial load and the native-close reply can both progress.
    for (var attempt = 0;
        attempt < 40 && !calls.contains('destroy');
        attempt++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    expect(calls.where((entry) => entry == 'destroy'), hasLength(1),
        reason: calls.join(', '));
    expect(calls.indexOf('prevent=false'), lessThan(calls.indexOf('destroy')));
    expect(savedAtDestroy, isNotNull);
    final prefs =
        WindowPreferences.fromMap(savedAtDestroy!.cast<String, dynamic>());
    expect(prefs.closeToTray, isFalse);
    expect(prefs.bounds?.width, width);
    expect(tester.takeException(), isNull);
  });
  testWidgets('A wrapped command is visible before Enter can execute it',
      (tester) async {
    tester.view.physicalSize = const Size(500, 330);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    int? selected;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          final result = await showChronoCommands(context, commands: [
            for (var i = 0; i < 22; i++)
              _option('步骤 $i', '', () => selected = i)
          ]);
          result?.invoke();
        },
        child: const Text('show'),
      ),
    )));
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
    expect(find.text('步骤 0').hitTestable(), findsOneWidget);
    expect(find.text('步骤 21').hitTestable(), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(find.text('步骤 21').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('步骤 0').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(selected, 21);
  });

  testWidgets(
      'A failed window save stays open and retries without replacing old data',
      (tester) async {
    final directory = await _prepare(tester);
    final files = Directory('${directory.path}/clock_calendar_app')
      ..createSync(recursive: true);
    final previous = File('${files.path}/window.json')
      ..writeAsStringSync(jsonEncode(const WindowPreferences(
        holidayAutoUpdate: false,
        bounds: Rect.fromLTWH(14, 12, 900, 540),
      ).toMap()));
    final hold = Directory('${files.path}/window.json.next')..createSync();
    const channel = MethodChannel('window_manager');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var destroyed = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getBounds') {
        return {'x': 25.0, 'y': 40.0, 'width': 1110.0, 'height': 690.0};
      }
      if (call.method == 'destroy') destroyed++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _openWorkspace(tester, directory);
    final oldBytes = previous.readAsStringSync();
    final listener = windowManager.listeners.single;
    listener.onWindowClose();
    for (var attempt = 0;
        attempt < 180 && find.text('没有正常退出').evaluate().isEmpty;
        attempt++) {
      await tester.pump(const Duration(milliseconds: 10));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)));
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('尚未保存：窗口设置'), findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((widget) => widget.data)
            .whereType<String>()
            .join(' | '));
    expect(destroyed, 0);
    expect(previous.readAsStringSync(), oldBytes);
    hold.deleteSync();
    await tester.tap(find.text('返回').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    listener.onWindowClose();
    for (var attempt = 0; attempt < 180 && destroyed == 0; attempt++) {
      await tester.pump(const Duration(milliseconds: 10));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)));
    }
    expect(destroyed, 1);
    final saved = WindowPreferences.fromMap(
        (jsonDecode(previous.readAsStringSync()) as Map)
            .cast<String, dynamic>());
    expect(saved.bounds?.width, 1110);
  });
  testWidgets(
      'Second hand motion setting updates the dial and saves unknown preferences',
      (tester) async {
    final directory = await _prepare(tester);
    final data = Directory('${directory.path}/clock_calendar_app')
      ..createSync(recursive: true);
    final file = File('${data.path}/window.json')
      ..writeAsStringSync(jsonEncode({
        ...const WindowPreferences(holidayAutoUpdate: false).toMap(),
        'futureUserSetting': {'kept': true},
      }));
    const channel = MethodChannel('window_manager');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getBounds') {
        return {'x': 18.0, 'y': 22.0, 'width': 1120.0, 'height': 760.0};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(ClockCalendarApp(dataDirectory: directory));
    for (var i = 0; i < 36; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    expect(
        tester
            .widget<ClockWidget>(find.byType(ClockWidget).first)
            .smoothSeconds,
        isTrue);
    await tester.tap(find.byTooltip('窗口设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final entry = find.widgetWithText(SwitchListTile, '平滑秒针');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(entry).value, isFalse);
    expect(
        tester
            .widget<ClockWidget>(find.byType(ClockWidget).first)
            .smoothSeconds,
        isFalse);
    Map<dynamic, dynamic> read() => jsonDecode(file.readAsStringSync()) as Map;
    for (var i = 0; i < 180 && read()['smoothSeconds'] != false; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)));
    }
    expect(read()['smoothSeconds'], isFalse);
    expect(read()['futureUserSetting'], {'kept': true});
  });
  testWidgets(
      'Stopwatch capsule retains the same running stopwatch and laps after expand',
      (tester) async {
    final directory = await _prepare(tester);
    const channel = MethodChannel('window_manager');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getBounds') {
        return {'x': 20.0, 'y': 24.0, 'width': 1120.0, 'height': 760.0};
      }
      if (call.method == 'getSize') return {'width': 1120.0, 'height': 760.0};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _openWorkspace(tester, directory);
    await _ctrl(tester, LogicalKeyboardKey.digit2);
    final original =
        tester.widget<StopwatchView>(find.byType(StopwatchView)).controller;
    original.start();
    await tester.pump();
    await tester.tap(find.byTooltip('更多功能'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('计时胶囊'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final capsule = tester.widget<TimerCapsule>(find.byType(TimerCapsule));
    expect(capsule.stopwatch, same(original));
    expect(capsule.preferStopwatch, isTrue);
    expect(find.text('秒表').hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(360, 100);
    await tester.pump();
    await tester.tap(find.byTooltip('计圈'));
    await tester.pump();
    expect(original.state.laps, hasLength(1));
    await tester.tap(find.byTooltip('展开'));
    for (var i = 0;
        i < 80 && find.byType(TimerCapsule).evaluate().isNotEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 12));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 6)));
    }
    tester.view.physicalSize = const Size(1120, 760);
    await tester.pump();
    expect(find.byType(TimerCapsule), findsNothing);
    final expanded =
        tester.widget<StopwatchView>(find.byType(StopwatchView)).controller;
    expect(expanded, same(original));
    expect(expanded.state.laps, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
