import 'package:clock_calendar_app/widgets/clock_dial_painter.dart';
import 'package:clock_calendar_app/widgets/clock_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ClockDialHandsPainter hands(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<ClockDialHandsPainter>()
      .single;

  testWidgets('系统减少动画时秒针离散更新，数字时间继续走时', (tester) async {
    var now = DateTime(2026, 12, 12, 13, 14, 15, 250);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: ClockWidget(now: () => now),
      ),
    ));

    expect(tester.hasRunningAnimations, isFalse);
    expect(hands(tester).time.value.millisecond, 0);
    expect(find.text('13:14:15'), findsOneWidget);
    now = DateTime(2026, 12, 12, 13, 14, 15, 500);
    await tester.pump(const Duration(milliseconds: 250));
    expect(hands(tester).time.value.second, 15);
    expect(hands(tester).time.value.millisecond, 0);
    now = DateTime(2026, 12, 12, 13, 14, 16);
    await tester.pump(const Duration(milliseconds: 500));
    expect(hands(tester).time.value.second, 16);
    expect(find.text('13:14:16'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('隐藏时停止扫秒，返回后立即刷新指针与数字', (tester) async {
    var now = DateTime(2026, 12, 12, 13, 14, 15);
    DateTime readNow() => now;
    Widget clock(bool enabled) => MaterialApp(
          home: TickerMode(
            enabled: enabled,
            child: ClockWidget(now: readNow),
          ),
        );

    await tester.pumpWidget(clock(true));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(clock(false));
    expect(tester.hasRunningAnimations, isFalse);
    now = DateTime(2026, 12, 12, 13, 14, 20);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('13:14:15'), findsOneWidget);
    await tester.pumpWidget(clock(true));
    expect(find.text('13:14:20'), findsOneWidget);
    expect(hands(tester).time.value.second, 20);
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('没有数字标签的表盘在减少动画时仍逐秒更新', (tester) async {
    var now = DateTime(2026, 12, 12, 13, 14, 15);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: ClockWidget(
          now: () => now,
          showTimeChip: false,
          showDateChip: false,
        ),
      ),
    ));
    now = DateTime(2026, 12, 12, 13, 14, 16);
    await tester.pump(const Duration(seconds: 1));
    expect(hands(tester).time.value.second, 16);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
