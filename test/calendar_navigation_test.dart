import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:clock_calendar_app/widgets/calendar_widget.dart';

void main() {
  testWidgets('日历控制器在页面重建后恢复月份和选中日期', (tester) async {
    tester.view.physicalSize = const Size(760, 500);
    tester.view.devicePixelRatio = 1;
    final calendar = CalendarController(initialDate: DateTime(2026, 12, 12));
    Widget page() => MaterialApp(
          home: Scaffold(
            body: CalendarWidget(autoUpdate: false, controller: calendar),
          ),
        );
    await tester.pumpWidget(page());
    await tester.tap(find.byTooltip('上个月'));
    await tester.pump();
    await tester.tap(find.text('20'));
    await tester.pump();
    expect(calendar.displayDate, DateTime(2026, 11));
    expect(calendar.selectedDate, DateTime(2026, 11, 20));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(page());
    expect(find.text('2026年11月'), findsOneWidget);
    expect(find.text('2026年11月20日 周五'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('选中节气日后说明文字保持高对比度', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    final controller = CalendarController(initialDate: DateTime(2026, 12, 12));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CalendarWidget(autoUpdate: false, controller: controller),
      ),
    ));
    await tester.tap(find.text('22'));
    await tester.pump();
    final holidayLabel = tester.widget<Text>(find.text('冬至'));
    expect(holidayLabel.style?.color, Colors.white);
    expect(tester.takeException(), isNull);
  });
  testWidgets('切换月份后可返回今天', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: CalendarWidget(autoUpdate: false))));
    final now = DateTime.now();
    await tester.tap(find.byTooltip('上个月'));
    await tester.pump();
    final previous = DateTime(now.year, now.month - 1);
    expect(find.text('${previous.year}年${previous.month}月'), findsOneWidget);
    await tester.tap(find.byTooltip('返回今天'));
    await tester.pump();
    expect(find.text('${now.year}年${now.month}月'), findsOneWidget);
  });
}
