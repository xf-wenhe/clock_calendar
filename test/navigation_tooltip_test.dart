import 'dart:io';

import 'package:clock_calendar_app/main.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('导航标签短暂停留不弹出提示，跨标签悬停时提示不重叠', (tester) async {
    tester.view.physicalSize = const Size(1266, 713);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = Directory.systemTemp.createTempSync('chrono-tooltip-');
    addTearDown(() => data.deleteSync(recursive: true));
    await tester.pumpWidget(ClockCalendarApp(dataDirectory: data));
    await tester.pump(const Duration(seconds: 1));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    final calendarTip = find.text('时钟日历', findRichText: true);
    // “秒表” is both a persistent tab label and its hover caption.
    final stopwatchText = find.text('秒表', findRichText: true);

    await mouse.moveTo(tester.getCenter(find.byTooltip('时钟日历')));
    await tester.pump(const Duration(milliseconds: 200));
    final tipShownImmediately = calendarTip.evaluate().isNotEmpty;
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 200));
    expect(calendarTip, findsOneWidget);

    await mouse.moveTo(tester.getCenter(find.byTooltip('秒表')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(calendarTip, findsOneWidget);
    expect(stopwatchText, findsOneWidget, reason: '旧提示消失前不应叠加新提示');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(calendarTip, findsNothing);
    expect(stopwatchText, findsOneWidget);

    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 200));
    expect(calendarTip, findsNothing);
    expect(stopwatchText, findsNWidgets(2));
    expect(tipShownImmediately, isFalse);
  });
}
