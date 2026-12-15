import 'package:clock_calendar_app/pomodoro/pomodoro_controller.dart';
import 'package:clock_calendar_app/widgets/chrono_activity_indicator.dart';
import 'package:clock_calendar_app/timing/countdown_controller.dart';
import 'package:clock_calendar_app/timing/stopwatch_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Active status survives app navigation and lists parallel timers',
      (tester) async {
    var ticks = 10000;
    final countdown = CountdownController(now: () => ticks, autoTick: false);
    final stopwatch = StopwatchController(now: () => ticks);
    final focus = PomodoroController(autoTick: false);
    var visible = true;
    var compact = false;
    ChronoActivity? opened;
    late StateSetter update;

    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: StatefulBuilder(builder: (context, setState) {
        update = setState;
        return TickerMode(
            enabled: visible,
            child: ChronoActivityIndicator(
                countdown: countdown,
                pomodoro: focus,
                stopwatch: stopwatch,
                compact: compact,
                onOpen: (item) => opened = item));
      }),
    )));
    expect(find.byKey(const Key('chrono-live-timer')), findsNothing);

    countdown.setDuration(30000);
    countdown.start();
    await tester.pump();
    expect(find.text('00:30'), findsOneWidget);
    ticks += 2000;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:28'), findsOneWidget);
    await tester.tap(find.byKey(const Key('chrono-live-timer')));
    expect(opened, ChronoActivity.countdown);

    stopwatch.start();
    await tester.pump();
    expect(find.byKey(const Key('chrono-live-timers')), findsOneWidget);
    await tester.tap(find.byKey(const Key('chrono-live-timers')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('倒计时 00:28'), findsOneWidget);
    await tester.tap(find.text('秒表 00:00'));
    await tester.pumpAndSettle();
    expect(opened, ChronoActivity.stopwatch);

    update(() => visible = false);
    await tester.pump();
    expect(find.byKey(const Key('chrono-live-timers')), findsNothing);
    ticks += 10000;
    update(() {
      compact = true;
      visible = true;
    });
    await tester.pump();
    expect(find.text('00:18'), findsNothing);
    expect(find.byTooltip('倒计时 00:18；秒表 00:10'), findsOneWidget);

    countdown.pause();
    stopwatch.pause();
    await tester.pump();
    expect(find.byTooltip('倒计时 00:18 · 已暂停；秒表 00:10 · 已暂停'), findsOneWidget);
    stopwatch.reset();
    countdown.reset();
    await tester.pump();
    expect(find.byKey(const Key('chrono-live-timers')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    countdown.dispose();
    stopwatch.dispose();
    focus.dispose();
  });
  testWidgets(
      'The remaining timer can be opened after the other ends in the menu',
      (tester) async {
    var time = 1000;
    final countdown = CountdownController(now: () => time, autoTick: false);
    final stopwatch = StopwatchController(now: () => time);
    final focus = PomodoroController(autoTick: false);
    ChronoActivity? choice;
    countdown
      ..setDuration(1500)
      ..start();
    stopwatch.start();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: ChronoActivityIndicator(
          countdown: countdown,
          pomodoro: focus,
          stopwatch: stopwatch,
          onOpen: (item) => choice = item),
    )));
    await tester.tap(find.byKey(const Key('chrono-live-timers')));
    await tester.pumpAndSettle();
    time = 2500;
    countdown.check();
    await tester.pump();
    expect(find.text('秒表 00:00'), findsOneWidget);
    await tester.tap(find.text('秒表 00:00'));
    await tester.pumpAndSettle();
    expect(choice, ChronoActivity.stopwatch);
    await tester.pumpWidget(const SizedBox.shrink());
    countdown.dispose();
    focus.dispose();
    stopwatch.dispose();
  });
}
