import 'package:clock_calendar_app/widgets/clock_workspace.dart';
import 'package:clock_calendar_app/widgets/clock_widget.dart';
import 'package:clock_calendar_app/widgets/calendar_widget.dart';
import 'package:clock_calendar_app/widgets/stopwatch_view.dart';
import 'package:clock_calendar_app/timing/stopwatch_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpWorkspace(
    WidgetTester tester, {
    required Size size,
    required bool showStopwatch,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ClockWorkspace(
          clock: const Text('主时钟'),
          calendar: const Text('月历区'),
          stopwatch: const Text('秒表区'),
          showStopwatch: showStopwatch,
        ),
      ),
    ));
  }

  testWidgets('切换到秒表时主时钟常驻，月历不接收输入', (tester) async {
    await pumpWorkspace(
      tester,
      size: const Size(1120, 760),
      showStopwatch: true,
    );

    expect(find.text('主时钟'), findsOneWidget);
    expect(find.text('秒表区'), findsOneWidget);
    expect(find.text('月历区').hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏、窄屏和短窗口均有有限布局约束', (tester) async {
    for (final size in [
      const Size(1120, 760),
      const Size(840, 620),
      const Size(420, 780),
      const Size(760, 480),
    ]) {
      await pumpWorkspace(
        tester,
        size: size,
        showStopwatch: false,
      );

      expect(find.text('主时钟'), findsOneWidget, reason: '$size');
      expect(find.text('月历区'), findsOneWidget, reason: '$size');
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });

  testWidgets('切换月历期间秒表累计时间并在返回时显示最新读数', (tester) async {
    var now = 0;
    final stopwatch = StopwatchController(now: () => now)..start();
    addTearDown(stopwatch.dispose);

    Widget buildWorkspace({required bool showStopwatch}) => MaterialApp(
          home: Scaffold(
            body: ClockWorkspace(
              clock: const Text('主时钟'),
              calendar: const Text('月历区'),
              stopwatch: StopwatchView(controller: stopwatch),
              showStopwatch: showStopwatch,
            ),
          ),
        );

    await tester.pumpWidget(buildWorkspace(showStopwatch: false));
    now = 3500;
    await tester.pumpWidget(buildWorkspace(showStopwatch: true));

    expect(find.text('00:00:03.50'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('无界高度父滚动区使用有限高度纵向工作区', (tester) async {
    tester.view.physicalSize = const Size(1120, 760);
    tester.view.devicePixelRatio = 1;
    final stopwatch = StopwatchController();
    addTearDown(stopwatch.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ClockWorkspace(
            clock: const ClockWidget(),
            calendar: const CalendarWidget(autoUpdate: false),
            stopwatch: StopwatchView(controller: stopwatch),
            showStopwatch: false,
          ),
        ),
      ),
    ));

    final clock = tester.getRect(find.byType(ClockWidget));
    final calendar = tester.getRect(find.byType(CalendarWidget));
    expect(clock.height.isFinite, isTrue);
    expect(calendar.height.isFinite, isTrue);
    expect(calendar.top, greaterThan(clock.bottom));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('短窗滚动工作区后可读取完整生产月历', (tester) async {
    tester.view.physicalSize = const Size(760, 406);
    tester.view.devicePixelRatio = 1;
    // Keep the Dec → Jan year-boundary check independent of the host clock.
    DateTime sampleNow() => DateTime(2026, 12, 14, 19, 15);
    final stopwatch = StopwatchController();
    addTearDown(stopwatch.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ClockWorkspace(
          clock: ClockWidget(now: sampleNow),
          calendar: CalendarWidget(autoUpdate: false, now: sampleNow),
          stopwatch: StopwatchView(controller: stopwatch),
          showStopwatch: false,
        ),
      ),
    ));
    final workspaceScroll = find
        .descendant(
          of: find.byType(ClockWorkspace),
          matching: find.byType(SingleChildScrollView),
        )
        .first;
    await tester.drag(workspaceScroll, const Offset(0, -330));
    await tester.pump();
    final calendar = tester.getRect(find.byType(CalendarWidget));
    expect(calendar.height, greaterThanOrEqualTo(470));
    final calendarScrollable = find
        .descendant(
          of: find.byType(CalendarWidget),
          matching: find.byType(Scrollable),
        )
        .first;
    expect(
      tester
          .state<ScrollableState>(calendarScrollable)
          .position
          .maxScrollExtent,
      0,
    );
    await tester.tap(find.byTooltip('下个月'));
    await tester.pump();
    expect(find.text('2027年1月'), findsOneWidget);
    expect(
      tester
          .state<ScrollableState>(calendarScrollable)
          .position
          .maxScrollExtent,
      0,
    );
    expect(find.byTooltip('返回今天').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
