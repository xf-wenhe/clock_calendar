import 'package:clock_calendar_app/main.dart';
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
  testWidgets('进入迷你再展开保留日历月份', (tester) async {
    tester.view.physicalSize = const Size(1120, 760);
    tester.view.devicePixelRatio = 1;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'),
            (call) async {
      if (call.method == 'getBounds') {
        return <String, double>{'x': 0, 'y': 0, 'width': 1120, 'height': 760};
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null));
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
    await tester.tap(find.byTooltip('迷你模式'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 250));
    final mini = find.byType(MiniClockView);
    expect(mini, findsOneWidget);
    final expand = find.ancestor(
      of: find.descendant(of: mini, matching: find.byTooltip('展开时钟')),
      matching: find.byType(IconButton),
    );
    tester.widget<IconButton>(expand).onPressed!();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(MiniClockView), findsNothing);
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
    expect(find.text('秒表'), findsNothing);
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
