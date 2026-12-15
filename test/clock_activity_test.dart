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

  Widget sample(DateTime Function() read,
          {bool smooth = true,
          bool seconds = true,
          bool enabled = true,
          bool reduce = false,
          bool labels = true,
          bool use24Hour = true}) =>
      MaterialApp(
          home: Builder(
              builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(disableAnimations: reduce),
                  child: TickerMode(
                      enabled: enabled,
                      child: ClockWidget(
                          now: read,
                          smoothSeconds: smooth,
                          showTimeChip: labels,
                          showDateChip: labels,
                          showSeconds: seconds,
                          use24Hour: use24Hour)))));

  testWidgets('相同 100 帧：平滑逐帧通知，逐秒只在两个边界通知，隐藏无通知', (tester) async {
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final dpr in [1.0, 1.5, 2.0]) {
      tester.view.physicalSize = Size(420 * dpr, 500 * dpr);
      tester.view.devicePixelRatio = dpr;
      var now = DateTime(2026, 12, 14, 8);
      var samples = 0;
      DateTime read() {
        samples++;
        return now;
      }

      await tester.pumpWidget(sample(read));
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue);
      final handTime = hands(tester).time;
      var notifications = 0;
      void changed() {
        notifications++;
      }

      handTime.addListener(changed);
      Future<int> advance() async {
        notifications = 0;
        samples = 0;
        const step = Duration(milliseconds: 20);
        for (var i = 0; i < 100; i++) {
          now = now.add(step);
          await tester.pump(step);
        }
        expect(hands(tester).time, same(handTime));
        expect(tester.takeException(), isNull);
        return notifications;
      }

      final sweep = await advance();
      expect(sweep, 100);
      expect(handTime.value, now);
      expect(find.text('08:00:02'), findsOneWidget);
      await tester.pumpWidget(sample(read, smooth: false));
      expect(tester.hasRunningAnimations, isFalse);
      final quiet = await advance();
      expect(quiet, 2);
      expect(samples, 2);
      expect(handTime.value, now);
      expect(find.text('08:00:04'), findsOneWidget);
      await tester.pumpWidget(sample(read, smooth: false, enabled: false));
      final hidden = await advance();
      expect(hidden, 0);
      expect(samples, 0);
      expect(find.text('08:00:04'), findsOneWidget);
      await tester.pumpWidget(sample(read, enabled: false));
      expect(samples, 0);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(sample(read));
      expect(handTime.value, now);
      expect(find.text('08:00:06'), findsOneWidget);
      expect(tester.hasRunningAnimations, isTrue);
      debugPrint(
          'CHRONO_HANDS dpr=$dpr simulated=100x20ms sweep=$sweep quiet=$quiet hidden=$hidden');
      handTime.removeListener(changed);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('减动与用户偏好切换立即生效；主表与纯表盘均按真实整秒追齐', (tester) async {
    var now = DateTime(2026, 12, 14, 20, 1, 2, 789, 456);
    DateTime read() => now;
    for (final labels in [true, false]) {
      await tester.pumpWidget(sample(read, labels: labels, smooth: false));
      final time = hands(tester).time;
      expect(tester.hasRunningAnimations, isFalse);
      expect(
          time.value,
          DateTime(
              now.year, now.month, now.day, now.hour, now.minute, now.second));
      expect(hands(tester).showSeconds, isTrue);
      await tester.pumpWidget(sample(read, labels: labels));
      expect(hands(tester).time, same(time));
      expect(time.value, now);
      expect(tester.hasRunningAnimations, isTrue);

      await tester.pumpWidget(sample(read, labels: labels, reduce: true));
      expect(tester.hasRunningAnimations, isFalse);
      expect(time.value.microsecond, 0);
      expect(time.value.millisecond, 0);
      await tester.pumpWidget(
          sample(read, labels: labels, reduce: true, smooth: false));
      await tester.pumpWidget(sample(read, labels: labels, reduce: true));
      expect(tester.hasRunningAnimations, isFalse);

      // The next 211 ms cross the boundary. A late frame must catch up
      // immediately rather than replaying missed seconds one by one.
      final before = time.value;
      now = now.add(const Duration(milliseconds: 210));
      await tester.pump(const Duration(milliseconds: 210));
      expect(time.value, before);
      now = now.add(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(time.value, before.add(const Duration(seconds: 1)));
      now = now.add(const Duration(seconds: 8, milliseconds: 789));
      await tester.pump(const Duration(seconds: 1));
      expect(time.value, before.add(const Duration(seconds: 9)));
      await tester.pumpWidget(sample(read, labels: labels));
      expect(tester.hasRunningAnimations, isTrue);
      expect(time.value, now);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('1×、1.5×、2× 跨年整秒：指针、十二小时制、日期和日进度同帧改变', (tester) async {
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final dpr in [1.0, 1.5, 2.0]) {
      tester.view.physicalSize = Size(400 * dpr, 520 * dpr);
      tester.view.devicePixelRatio = dpr;
      for (final smooth in [false, true]) {
        var now = DateTime(2026, 12, 31, 23, 59, 59, 999, 990);
        DateTime read() => now;
        await tester.pumpWidget(sample(read, smooth: smooth, use24Hour: false));
        expect(find.text('下午 11:59:59'), findsOneWidget);
        expect(find.text('12月31日  周四'), findsOneWidget);
        expect(find.textContaining('今日已过 99%'), findsOneWidget);
        expect(hands(tester).time.value.second, 59);
        now = now.add(const Duration(milliseconds: 1));
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.text('上午 12:00:00'), findsOneWidget);
        expect(find.text('1月1日  周五'), findsOneWidget);
        expect(find.textContaining('今日已过 0%'), findsOneWidget);
        expect(hands(tester).time.value, smooth ? now : DateTime(2027));
        expect(tester.hasRunningAnimations, smooth);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
  });

  testWidgets('隐藏秒保持整分钟定时，无扫针，不因逐秒设置反复读取时钟', (tester) async {
    for (final smooth in [false, true]) {
      var reads = 0;
      var now = DateTime(2026, 12, 31, 23, 59, 1, 250);
      DateTime read() {
        reads++;
        return now;
      }

      await tester.pumpWidget(sample(read, smooth: smooth, seconds: false));
      expect(hands(tester).showSeconds, isFalse);
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text('23:59'), findsOneWidget);
      final start = reads;
      const almost = Duration(milliseconds: 58749);
      now = now.add(almost);
      await tester.pump(almost);
      await tester.pumpWidget(sample(read, smooth: !smooth, seconds: false));
      expect(reads, start);
      expect(tester.hasRunningAnimations, isFalse);
      now = now.add(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(reads, start + 1);
      expect(find.text('00:00'), findsOneWidget);
      expect(find.text('1月1日  周五'), findsOneWidget);
      expect(hands(tester).time.value, now);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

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
