import 'dart:io';

import 'package:clock_calendar_app/main.dart';
import 'package:clock_calendar_app/services/window_preferences.dart';
import 'package:clock_calendar_app/widgets/clock_widget.dart';
import 'package:clock_calendar_app/widgets/calendar_widget.dart';
import 'package:clock_calendar_app/widgets/mini_clock_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<void> _openMoreMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip('更多功能'));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('关闭到托盘隐藏窗口，托盘点击恢复窗口', (tester) async {
    tester.view.physicalSize = const Size(1120, 760);
    tester.view.devicePixelRatio = 1;
    final appDirectory = (await tester.runAsync(() =>
        Directory.systemTemp.createTemp('clock-calendar-tray-widget-test-')))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await appDirectory.delete(recursive: true);
      });
    });

    var visible = true;
    var preventClose = false;
    final windowCalls = <String>[];
    const windowChannel = MethodChannel('window_manager');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async {
      windowCalls.add(call.method);
      switch (call.method) {
        case 'getBounds':
          return <String, double>{
            'x': 30,
            'y': 40,
            'width': 1120,
            'height': 760,
          };
        case 'isVisible':
          return visible;
        case 'isMinimized':
        case 'isFullScreen':
          return false;
        case 'setPreventClose':
          preventClose = (call.arguments as Map)['isPreventClose'] == true;
        case 'hide':
          visible = false;
        case 'show':
          visible = true;
        case 'focus':
          break;
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null));

    const trayChannel = MethodChannel('tray_manager');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(trayChannel, (call) async => null);
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(trayChannel, null));

    const screenChannel = MethodChannel('screen_retriever');
    const display = <String, Object>{
      'id': 1,
      'size': {'width': 1920.0, 'height': 1080.0},
      'visiblePosition': {'x': 0.0, 'y': 0.0},
      'visibleSize': {'width': 1920.0, 'height': 1040.0},
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(screenChannel, (call) async {
      if (call.method == 'getAllDisplays') {
        return {
          'displays': [display],
        };
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(screenChannel, null));

    await tester.pumpWidget(ClockCalendarApp(
      dataDirectory: appDirectory,
      initialWindowPreferences: const WindowPreferences(
        closeToTray: true,
        holidayAutoUpdate: false,
      ),
    ));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(preventClose, isTrue);
    expect(windowCalls, contains('setPreventClose'));
    expect(find.byType(ClockWidget), findsOneWidget);
    expect(tester.takeException(), isNull);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const codec = StandardMethodCodec();
    Future<void> sendPlatformCall(String channel, MethodCall call) async {
      final ByteData? reply = await messenger.handlePlatformMessage(
        channel,
        codec.encodeMethodCall(call),
        null,
      );
      expect(reply, isNotNull);
      codec.decodeEnvelope(reply!);
    }

    await sendPlatformCall(
      'window_manager',
      const MethodCall('onEvent', {'eventName': 'close'}),
    );
    await tester.pump();
    expect(windowCalls, contains('hide'));
    expect(windowCalls, isNot(contains('destroy')));
    expect(visible, isFalse);
    expect(find.byType(ClockWidget).hitTestable(), findsNothing);

    await sendPlatformCall(
        'tray_manager', const MethodCall('onTrayIconMouseDown'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(windowCalls, containsAll(['show', 'focus']));
    expect(visible, isTrue);
    expect(find.byType(ClockWidget).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('进入迷你再展开保留日历月份', (tester) async {
    tester.view.physicalSize = const Size(1120, 760);
    tester.view.devicePixelRatio = 1;
    final backdropCalls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'),
            (call) async {
      if (call.method == 'setBackgroundColor') {
        backdropCalls.add('accent');
      }
      if (call.method == 'getBounds') {
        return <String, double>{'x': 0, 'y': 0, 'width': 1120, 'height': 760};
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null));
    const glassChannel = MethodChannel('clock_calendar_app/window_glass');
    final miniModes = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(glassChannel, (call) async {
      if (call.method == 'setMiniMode') {
        miniModes.add(call.arguments as bool);
      } else if (call.method == 'apply') {
        final enabled = (call.arguments as Map)['enabled'] as bool;
        backdropCalls.add(enabled ? 'enable' : 'reset');
      }
      return true;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(glassChannel, null));
    const screenChannel = MethodChannel('screen_retriever');
    const display = <String, Object>{
      'id': 1,
      'size': {'width': 1920.0, 'height': 1080.0},
      'visiblePosition': {'x': 0.0, 'y': 0.0},
      'visibleSize': {'width': 1920.0, 'height': 1040.0},
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(screenChannel, (call) async {
      switch (call.method) {
        case 'getPrimaryDisplay':
          return display;
        case 'getAllDisplays':
          return {
            'displays': [display]
          };
        case 'getCursorScreenPoint':
          return {'x': 10.0, 'y': 10.0};
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(screenChannel, null));
    await tester.pumpWidget(const ClockCalendarApp());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('上个月'));
    await tester.pump();
    final now = DateTime.now();
    final previous = DateTime(now.year, now.month - 1);
    final label = '${previous.year}年${previous.month}月';
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final selectedDate =
        '${now.year}年${now.month}月${now.day}日 ${weekdays[now.weekday - 1]}';
    expect(find.text(label), findsOneWidget);
    backdropCalls.clear();
    await tester.tap(find.byTooltip('迷你模式'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 250));
    final mini = find.byType(MiniClockView);
    expect(mini, findsOneWidget);
    expect(miniModes, [true]);
    expect(tester.widget<MiniClockView>(mini).nativeBackdrop, isFalse);
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      glassChannel.name,
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('changed', false)),
      (_) {},
    );
    await tester.pump();
    expect(backdropCalls, ['reset'], reason: '迷你窗口不能重新开启矩形透明背景');
    final expand = find.ancestor(
      of: find.descendant(of: mini, matching: find.byTooltip('展开时钟')),
      matching: find.byType(IconButton),
    );
    tester.widget<IconButton>(expand).onPressed!();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(MiniClockView), findsNothing);
    expect(miniModes, [true, false]);
    expect(backdropCalls.last, 'enable', reason: '展开后恢复系统磨砂');
    expect(find.text(label), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(CalendarWidget),
        matching: find.text(selectedDate),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('窗口设置包含声音选择、静音和音量', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const ClockCalendarApp());
    await tester.tap(find.byTooltip('窗口设置'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('静音'), findsOneWidget);
    expect(find.text('提示音'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
  });
  testWidgets('可以打开番茄钟并返回日历', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const ClockCalendarApp());
    await _openMoreMenu(tester);
    await tester.tap(find.text('番茄钟').last);
    await tester.pump();
    expect(find.widgetWithText(TextField, '新任务'), findsOneWidget);
    expect(find.text('日历'), findsOneWidget);
    // The mode navigation remains visible while another feature is open.
    expect(find.text('秒表'), findsOneWidget);
    await tester.tap(find.byTooltip('时钟日历'));
    await tester.pump();
    expect(find.byType(CalendarWidget), findsOneWidget);
  });
  testWidgets('可以打开闹钟并返回日历', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const ClockCalendarApp());
    await _openMoreMenu(tester);
    await tester.tap(find.text('闹钟').last);
    await tester.pump();
    expect(find.text('新建闹钟'), findsOneWidget);
    await tester.tap(find.byTooltip('时钟日历'));
    await tester.pump();
    expect(find.byType(CalendarWidget), findsOneWidget);
  });
  testWidgets('可以打开倒计时并返回日历', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const ClockCalendarApp());
    await _openMoreMenu(tester);
    await tester.tap(find.text('倒计时').last);
    await tester.pump();
    expect(find.text('倒计时'), findsAtLeastNWidgets(1));
    await tester.tap(find.byTooltip('时钟日历'));
    await tester.pump();
    expect(find.byType(CalendarWidget), findsOneWidget);
  });
  testWidgets('可以在时钟日历和秒表之间切换', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const ClockCalendarApp());
    await tester.tap(find.byTooltip('秒表'));
    await tester.pump();
    expect(find.text('开始'), findsOneWidget);
    expect(find.byType(ClockWidget), findsOneWidget);
    await tester.tap(find.byTooltip('时钟日历'));
    await tester.pump();
    expect(find.byType(CalendarWidget), findsOneWidget);
  });
  testWidgets('App loads and shows clock and calendar',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(const ClockCalendarApp());

    expect(find.byType(ClockWidget), findsOneWidget);
    expect(find.byType(CalendarWidget), findsOneWidget);
  });

  testWidgets('Layout scales down on small desktop width',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 780);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(const ClockCalendarApp());
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(ClockWidget), findsOneWidget);
    expect(find.byType(CalendarWidget), findsOneWidget);
  });
}
