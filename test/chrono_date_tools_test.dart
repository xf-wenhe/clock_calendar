import 'package:clock_calendar_app/date_tools/civil_date.dart';
import 'package:clock_calendar_app/date_tools/date_tools.dart';
import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Finder _field(String key) => find.byKey(Key('dates-$key'));
final _route = find.byKey(const Key('chrono-date-tools'));

String _text(WidgetTester tester, String key) =>
    tester.widget<TextField>(_field(key)).controller!.text;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String key, String value) async {
  await Scrollable.ensureVisible(tester.element(_field(key)), alignment: .5);
  await tester.pumpAndSettle();
  await tester.enterText(_field(key), value);
  await tester.pumpAndSettle();
}

Future<List<DateTime?>> _open(
  WidgetTester tester, {
  DateTime? initial,
  DateTime Function()? now,
  Size viewport = const Size(1024, 720),
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final results = <DateTime?>[];
  await tester.pumpWidget(MaterialApp(
    theme: GlassTheme.light,
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(
      body: Builder(
          builder: (context) => TextButton(
                onPressed: () async {
                  final result = await showDateToolsDialog(context,
                      initialDate: initial,
                      now: now ?? () => DateTime(2024, 2, 28, 17, 31));
                  results.add(result);
                },
                child: const Text('打开'),
              )),
    ),
  ));
  await _tap(tester, find.text('打开'));
  expect(_route, findsOneWidget);
  expect(tester.takeException(), isNull);
  return results;
}

void main() {
  test(
      'strict civil input recognizes Chinese, full-width, compact and ISO forms',
      () {
    for (final text in [
      ' 2024-02-29 ',
      '2024/2/29',
      '2024.02.29',
      '2024年 2 月 29 日',
      '20240229',
      '２０２４年２月２９日',
      '２０２４／２／２９',
      '２０２４－０２－２９',
    ]) {
      final date = CivilDate.parse(text);
      expect(date, DateTime.utc(2024, 2, 29), reason: text);
      expect(CivilDate.format(date!), '2024-02-29');
      expect(CivilDate.weekday(date), '周四');
    }
  });

  test(
      'invalid day, mixed separators, normalized overflow and time input reject',
      () {
    for (final text in [
      '',
      '2024-02',
      '2024/2-29',
      '2024/2/29日',
      '2024-00-10',
      '1900-02-29',
      '2100年02月29日',
      '2023-02-29',
      '2024-11-31',
      '2026-12-00',
      '1899-12-31',
      '2101-01-01',
      '2026022',
      '202401001',
      '2026-12-14T00:00:00Z',
      '2026-02-01 12:30',
      '2 026-12-14',
      '1' * 256,
    ]) {
      expect(CivilDate.parse(text), isNull, reason: text);
    }
    expect(CivilDate.parse('2000-02-29'), DateTime.utc(2000, 2, 29));
    expect(CivilDate.parse('1900-01-01'), CivilDate.first);
    expect(CivilDate.parse('2100-12-31'), CivilDate.last);
  });

  test(
      'signed day offsets are strict decimal, bounded before Duration arithmetic',
      () {
    expect(CivilDate.parseDays('－７'), -7);
    expect(CivilDate.parseDays('−18'), -18);
    expect(CivilDate.parseDays(' ＋３０ '), 30);
    expect(CivilDate.parseDays('-0'), 0);
    for (final text in [
      '',
      '-',
      '+',
      '+ 7',
      '+−1',
      '1.0',
      '0x10',
      '2e3',
      '3天',
      '9' * 200
    ]) {
      expect(CivilDate.parseDays(text), isNull, reason: text);
    }
    expect(CivilDate.shift(CivilDate.first, 73413), CivilDate.last);
    expect(CivilDate.shift(CivilDate.last, -73413), CivilDate.first);
    expect(CivilDate.shift(CivilDate.first, -1), isNull);
    expect(CivilDate.shift(CivilDate.last, 1), isNull);
    expect(CivilDate.shift(CivilDate.first, 0x7fffffffffffffff), isNull);
    expect(CivilDate.shift(CivilDate.last, -0x7fffffffffffffff), isNull);
    expect(CivilDate.shift(DateTime.utc(1899, 12, 31), 1), isNull);
    expect(CivilDate.shift(DateTime.utc(2101), -1), isNull);
    expect(CivilDate.shift(DateTime(2000, 3, 1, 15), -1),
        DateTime.utc(2000, 2, 29));
    expect(CivilDate.shift(DateTime.utc(2100, 3, 1), -1),
        DateTime.utc(2100, 2, 28));
  });

  test(
      'weekday counting excludes earlier date and includes later in both directions',
      () {
    final fri = DateTime.utc(2026, 3, 6);
    for (final (delta, expected) in const [
      (0, 0),
      (1, 0),
      (2, 0),
      (3, 1),
      (7, 5),
      (10, 6),
      (14, 10),
    ]) {
      final later = CivilDate.shift(fri, delta)!;
      final forward = CivilSpan(fri, later);
      final reverse = CivilSpan(later, fri);
      expect(forward.signedDays, delta);
      expect(reverse.signedDays, -delta);
      expect(forward.weekdays, expected);
      expect(reverse.weekdays, expected);
      expect(reverse.weekendDays, delta - expected);
    }
    final newYear = CivilSpan(DateTime.utc(2026, 12, 31), DateTime.utc(2027));
    expect(newYear.weekdays, 1); // No national-holiday deductions.
  });

  test('all 73,414 possible endpoints and rotating start weekdays match a walk',
      () {
    var date = CivilDate.first;
    var count = 0;
    var n = 0;
    while (!date.isAfter(CivilDate.last)) {
      final a = CivilSpan(CivilDate.first, date);
      final b = CivilSpan(date, CivilDate.first);
      if (a.weekdays != count ||
          b.weekdays != count ||
          a.days != n ||
          b.signedDays != -n ||
          a.weekendDays != n - count ||
          CivilDate.shift(date, -n) != CivilDate.first) {
        fail('wrong interval: $date');
      }
      n++;
      date = date.add(const Duration(days: 1));
      if (date.weekday <= 5) count++;
    }
    expect(n, 73414);
    expect(CivilSpan(CivilDate.first, CivilDate.last).weekdays, 52439);
    for (var shift = 0; shift < 7; shift++) {
      final first = CivilDate.shift(CivilDate.first, shift)!;
      var expected = 0;
      for (var i = 1; i <= 48; i++) {
        final end = CivilDate.shift(first, i)!;
        if (end.weekday <= 5) expected++;
        expect(CivilSpan(first, end).weekdays, expected);
        expect(CivilSpan(end, first).weekdays, expected);
      }
    }
  });

  test(
      'civil fields, not elapsed local time, handle 23/25 hour days and midnight',
      () {
    final almostMidnight = DateTime(2024, 2, 29, 23, 59, 59);
    expect(CivilDate.day(almostMidnight), DateTime.utc(2024, 2, 29));
    expect(CivilSpan(almostMidnight, DateTime.utc(2024, 3, 1, 0, 1)).days, 1);
    expect(
        CivilSpan(DateTime(2024, 3, 1, 0, 1), DateTime.utc(2024, 3, 1, 23))
            .days,
        0);
    for (final (a, b, offsetA, offsetB, hours) in [
      (DateTime.utc(2026, 3, 8, 5), DateTime.utc(2026, 3, 9, 4), -5, -4, 23),
      (DateTime.utc(2026, 11, 1, 4), DateTime.utc(2026, 11, 2, 5), -4, -5, 25),
    ]) {
      final localA = a.add(Duration(hours: offsetA));
      final localB = b.add(Duration(hours: offsetB));
      expect(b.difference(a).inHours, hours);
      expect(CivilSpan(localA, localB).signedDays, 1);
      expect(CivilDate.shift(localA, 1), localB);
    }
  });

  testWidgets(
      'public entry: selected calendar day, signed swap and explicit return',
      (tester) async {
    final results = await _open(tester, initial: DateTime(2026, 3, 6, 22));
    expect(_text(tester, 'start'), '2026-03-06');
    expect(_text(tester, 'target'), '2026-03-07');
    expect(find.text('相隔 1 天'), findsOneWidget);
    expect(find.text('周一至周五：0 天'), findsOneWidget);
    expect(find.textContaining('未扣除法定节假日'), findsOneWidget);
    await _enter(tester, 'target', '2026年3月9日');
    expect(find.text('目标比起始晚 3 天（+3）'), findsOneWidget);
    expect(find.text('周一至周五：1 天'), findsOneWidget);
    expect(find.text('周末：2 天'), findsOneWidget);
    await _tap(tester, find.text('对调起止'));
    expect(find.text('目标比起始早 3 天（-3）'), findsOneWidget);
    expect(find.text('周一至周五：1 天'), findsOneWidget);
    expect(results, isEmpty);
    await _tap(tester, _field('open-calendar'));
    expect(results, [DateTime.utc(2026, 3, 6)]);
    expect(_route, findsNothing);
  });

  testWidgets('mode switching keeps dates, negative offsets, leap day and zero',
      (tester) async {
    final results = await _open(tester);
    await _enter(tester, 'target', '2024-02-26');
    await _tap(tester, find.text('推算日期'));
    expect(_text(tester, 'days'), '-2');
    expect(find.text('2024-02-26 周一'), findsOneWidget);
    await _enter(tester, 'days', '０');
    expect(find.text('目标与起始同日（0 天）'), findsOneWidget);
    expect(find.text('周一至周五：0 天'), findsOneWidget);
    await _tap(tester, _field('offset-30'));
    expect(find.text('2024-03-29 周五'), findsOneWidget);
    await _enter(tester, 'days', '＋１');
    expect(find.text('2024-02-29 周四'), findsOneWidget);
    await _tap(tester, find.text('日期相隔'));
    expect(_text(tester, 'target'), '2024-02-29');
    await _tap(tester, _field('open-calendar'));
    expect(results, [DateTime.utc(2024, 2, 29)]);
  });

  testWidgets(
      'today and tomorrow act on the requested field, reset reads current day',
      (tester) async {
    var now = DateTime(2026, 12, 31, 23, 59);
    final results =
        await _open(tester, initial: DateTime(2000, 2, 29), now: () => now);
    await _tap(tester, _field('start-1'));
    await _tap(tester, _field('target-0'));
    expect(_text(tester, 'start'), '2027-01-01');
    expect(_text(tester, 'target'), '2026-12-31');
    expect(find.text('目标比起始早 1 天（-1）'), findsOneWidget);
    now = DateTime(2027, 1, 1);
    await _tap(tester, _field('reset'));
    expect(_text(tester, 'start'), '2027-01-01');
    expect(_text(tester, 'target'), '2027-01-02');
    await _tap(tester, find.byTooltip('关闭日期计算'));
    expect(results, [null]);
  });

  testWidgets(
      'range guard disables tomorrow, bad input cannot expose stale result',
      (tester) async {
    final results = await _open(tester,
        initial: DateTime.utc(2120), now: () => CivilDate.last);
    expect(_text(tester, 'start'), '2100-12-31');
    expect(_text(tester, 'target'), '2100-12-31');
    expect(tester.widget<TextButton>(_field('target-1')).onPressed, isNull);
    await _enter(tester, 'target', '2100-02-29');
    expect(find.textContaining('请输入有效日期'), findsOneWidget);
    expect(find.text('相隔 0 天'), findsNothing);
    expect(
        tester.widget<FilledButton>(_field('open-calendar')).onPressed, isNull);
    await _tap(tester, find.text('推算日期'));
    await _enter(tester, 'days', '+1');
    expect(find.textContaining('推算结果超出'), findsOneWidget);
    expect(
        tester.widget<FilledButton>(_field('open-calendar')).onPressed, isNull);
    expect(tester.widget<TextButton>(_field('offset-7')).onPressed, isNull);
    await _enter(tester, 'days', '-');
    expect(find.textContaining('请输入整数'), findsOneWidget);
    await _enter(tester, 'days', '-73413');
    expect(find.text('1900-01-01 周一'), findsOneWidget);
    await _tap(tester, _field('open-calendar'));
    expect(results, [CivilDate.first]);
  });

  testWidgets(
      'Enter moves between fields or previews; Escape cancels without navigation',
      (tester) async {
    final results = await _open(tester);
    await _enter(tester, 'start', '20240228');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(
        tester.widget<TextField>(_field('target')).focusNode!.hasFocus, isTrue);
    await _enter(tester, 'target', '２０２４年２月２９日');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('相隔 1 天'), findsOneWidget);
    expect(results, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(results, [null]);
  });

  testWidgets(
      'IME editing does not rewrite composition or trigger calendar navigation',
      (tester) async {
    final results = await _open(tester);
    final input = _field('start');
    await tester.showKeyboard(input);
    const value = TextEditingValue(
      text: '２０２４年２月２９日',
      selection: TextSelection.collapsed(offset: 10),
      composing: TextRange(start: 0, end: 10),
    );
    tester.testTextInput.updateEditingValue(value);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.value, value);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_route, findsOneWidget);
    expect(results, isEmpty);
    await _enter(tester, 'start', '2024-02-29');
    await _tap(tester, find.byTooltip('关闭日期计算'));
    expect(results, [null]);
  });

  testWidgets(
      'valid-looking composition is not actionable until the IME commits the same text',
      (tester) async {
    final results = await _open(tester);
    for (final field in ['start', 'target', 'days']) {
      if (field == 'days') {
        await _tap(tester, find.text('推算日期'));
      }
      final input = _field(field);
      await tester.showKeyboard(input);
      final text = _text(tester, field);
      final composing = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
        composing: TextRange(start: 0, end: text.length),
      );
      final oldAction =
          tester.widget<FilledButton>(_field('open-calendar')).onPressed;
      expect(oldAction, isNotNull);
      tester.testTextInput.updateEditingValue(composing);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(_field('open-calendar')).onPressed,
          isNull,
          reason: field);
      oldAction!(); // A stale click must re-check the composing range too.
      await tester.pumpAndSettle();
      expect(results, isEmpty);
      tester.testTextInput
          .updateEditingValue(composing.copyWith(composing: TextRange.empty));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(_field('open-calendar')).onPressed,
          isNotNull);
    }
    await _tap(tester, _field('open-calendar'));
    expect(results, [DateTime.utc(2024, 2, 29)]);
  });

  testWidgets('Tab moves between both visible inputs without applying',
      (tester) async {
    final results = await _open(tester);
    await _enter(tester, 'start', '2024-02-10');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
        tester.widget<TextField>(_field('target')).focusNode!.hasFocus, isTrue);
    expect(results, isEmpty);
    await _tap(tester, find.byTooltip('关闭日期计算'));
    expect(results, [null]);
  });

  for (final layout in const [
    (760.0, 420.0, 1.5),
    (360.0, 300.0, 2.0),
    (320.0, 230.0, 1.0),
    (320.0, 230.0, 2.0)
  ]) {
    testWidgets('compact text and validation $layout stay scrollable',
        (tester) async {
      final results = await _open(tester,
          viewport: Size(layout.$1, layout.$2), scale: layout.$3);
      await _tap(tester, find.text('推算日期'));
      await _enter(tester, 'start', '2024-02-31');
      await _enter(tester, 'days', '99x');
      expect(tester.widget<FilledButton>(_field('open-calendar')).onPressed,
          isNull);
      await _tap(tester, _field('reset'));
      await _enter(tester, 'days', '+30');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final headline = find.text('2024-03-29 周五');
      expect(headline, findsOneWidget);
      // On a short viewport the card can be taller than the scroll area.
      // Enter must show the computed date first, not only the weekend totals.
      final viewport = tester.getRect(find.byType(SingleChildScrollView));
      final top = tester.getTopLeft(headline).dy;
      expect(top, greaterThanOrEqualTo(viewport.top - 1));
      expect(top, lessThan(viewport.bottom));
      expect(results, isEmpty);
      await _tap(tester, _field('open-calendar'));
      expect(results, [DateTime.utc(2024, 3, 29)]);
      expect(tester.takeException(), isNull);
    });
  }
}
