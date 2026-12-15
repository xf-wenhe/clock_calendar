import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock_calendar_app/holiday_tools/holiday_search.dart';
import 'package:clock_calendar_app/holiday_tools/holiday_tools.dart';
import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

String _year(int year, List<(String, String, bool)> rows) => jsonEncode({
      'year': year,
      'days': [
        for (final row in rows)
          {'date': row.$1, 'name': row.$2, 'isOffDay': row.$3},
      ],
    });

Future<HolidaySearch> _find(DateTime start, Map<int, String> years,
        {List<int>? log}) =>
    HolidaySearch.load(start, (year) async {
      log?.add(year);
      return years[year] ?? (throw FlutterError('No bundled file'));
    });

Future<HolidaySearch> _real(DateTime start) => HolidaySearch.load(
    start, (year) => File('assets/holidays/$year.json').readAsString());

class _Bundle extends CachingAssetBundle {
  _Bundle(this.files, {this.wait});
  final Map<int, String> files;
  final Completer<void>? wait;
  final requests = <String>[];
  @override
  Future<ByteData> load(String key) async {
    requests.add(key);
    if (wait != null) await wait!.future;
    final file = files[int.tryParse(key.split('/').last.split('.').first)];
    if (file == null) throw FlutterError('Not bundled');
    return ByteData.sublistView(utf8.encode(file));
  }
}

final _route = find.byKey(const Key('chrono-holiday-tools'));
final _rest = find.byKey(const Key('holiday-open-off'));
final _work = find.byKey(const Key('holiday-open-work'));

Future<List<DateTime?>> _open(
  WidgetTester t,
  DateTime from, {
  AssetBundle? bundle,
  Size size = const Size(960, 690),
  double scale = 1,
}) async {
  final results = <DateTime?>[];
  t.view.devicePixelRatio = 1.5;
  t.view.physicalSize = size * 1.5;
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: GlassTheme.light.copyWith(platform: TargetPlatform.windows),
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(
        body: Builder(
            builder: (context) => TextButton(
                  onPressed: () async {
                    final target = await showHolidayToolsDialog(context,
                        initialDate: from, bundle: bundle);
                    results.add(target);
                  },
                  child: const Text('打开'),
                ))),
  ));
  await t.tap(find.text('打开'));
  await t.pumpAndSettle();
  expect(_route, findsOneWidget);
  expect(t.takeException(), isNull);
  return results;
}

void main() {
  final example = {
    2027: _year(2027, [
      ('2027-01-31', '春节', false),
      ('2027-02-05', '春节', true),
      ('2027-02-06', '春节', true),
      ('2027-02-07', '春节', true),
      ('2027-02-08', '春节', true),
      ('2027-02-14', '春节', false),
    ]),
  };
  test('随包：从十二月查元旦与补班；未标记的周末不能冒充休假', () async {
    final found = await _real(DateTime(2026, 12, 14, 23, 59));
    expect(found.from, DateTime.utc(2026, 12, 14));
    expect(found.rest.map((d) => d.date), [
      for (var n = 1; n <= 3; n++) DateTime.utc(2027, 1, n),
    ]);
    expect(found.rest.first.name, '元旦');
    expect(found.work!.date, DateTime.utc(2027, 1, 31));
    expect(found.work!.name, '春节');
    expect(found.firstGap, isNull);
    expect(found.openEnd, false);
    final weekday = await _real(DateTime(2020, 2, 3));
    expect(weekday.work!.date, DateTime.utc(2020, 2, 3));
    expect(weekday.work!.date.weekday, DateTime.monday);
  });

  test('随包：2019 年文件中的 2018 年末连休与补班，跨年全段合并', () async {
    final found = await _real(DateTime.utc(2018, 12, 28, 23));
    expect(found.rest.map((d) => d.date), [
      DateTime.utc(2018, 12, 30),
      DateTime.utc(2018, 12, 31),
      DateTime.utc(2019),
    ]);
    expect(found.work!.date, DateTime.utc(2018, 12, 29));
    expect(found.openEnd, false);
  });

  test('随包：首年之前仅认可明确连续行，最后一年保留孤立结果', () async {
    final missing = await _real(DateTime(2006, 12, 29));
    expect(missing.firstGap, DateTime.utc(2006, 12, 29));
    expect(missing.rest, isEmpty);
    expect(missing.work, isNull);
    final extra = await _real(DateTime(2006, 12, 30));
    expect(extra.work!.date, DateTime.utc(2006, 12, 30));
    expect(extra.rest.first.date, DateTime.utc(2007));
    final last = await _real(DateTime(2027, 10, 8));
    expect(last.rest, isEmpty);
    expect(last.work!.date, DateTime.utc(2027, 10, 9));
    expect(last.firstGap, DateTime.utc(2028));
  });

  test('随包：假期中途仅算含选中日的剩余连续日，遇班则立刻截断', () async {
    final found = await _real(DateTime(2027, 2, 8, 20));
    expect(found.rest.length, 6);
    expect(found.rest.first.date, found.from);
    expect(found.rest.last.date, DateTime.utc(2027, 2, 13));
    expect(found.work!.date, DateTime.utc(2027, 2, 14));
    expect(found.openEnd, false);
    expect(() => found.rest.clear(), throwsUnsupportedError);
  });

  test('跨年行不赋予整年覆盖；不跳过一天空白去拿晚到的补班', () async {
    final found = await _find(DateTime(2026, 12, 31), {
      2026: _year(2026, [
        ('2026-12-31', 'A', true),
        ('2027-01-01', 'B', true),
        ('2027-01-03', '漏日之后', false),
      ]),
      2028: _year(2028, [('2027-01-04', '另一邻年', false)]),
    });
    expect(found.rest.map((d) => d.name), ['A', 'B']);
    expect(found.work, isNull);
    expect(found.openEnd, isTrue);
    expect(found.firstGap, DateTime.utc(2027, 1, 2));
  });

  test('非法、空、错年和重复条目不会当作本年已覆盖', () async {
    final day = DateTime.utc(2026, 12, 31);
    for (final invalid in [
      '{',
      _year(2026, []),
      _year(2026, [('2026-02-30', '坏日', true)]),
      _year(2027, [('2026-12-31', '年份不符', false)]),
      _year(2026, [('2026-12-31', '甲', true), ('2026-12-31', '乙', false)]),
    ]) {
      final found = await _find(day, {
        2026: invalid,
        2027: _year(2027, [('2027-01-01', '后年', true)]),
      });
      expect(found.firstGap, day);
      expect(found.rest, isEmpty);
      expect(found.work, isNull);
    }
  });

  test('本年记录优先。缺年不能跳到明年，闰日按整天相邻计算', () async {
    final files = {
      2023: _year(2023, [('2024-02-29', '过期', false)]),
      2024: _year(2024, [
        ('2024-02-29', '闰日', true),
        ('2024-03-01', '继续', true),
        ('2024-03-03', '补班', false),
        ('2024-03-04', '第二段', true),
      ]),
    };
    final found = await _find(DateTime(2024, 2, 28, 23, 59), files);
    expect(found.rest.map((d) => d.name), ['闰日', '继续']);
    expect(found.rest.first.date.difference(found.from).inDays, 1);
    expect(found.work!.date, DateTime.utc(2024, 3, 3));
    final gap = await _find(DateTime(2022, 12, 31), files);
    expect(gap.firstGap, DateTime.utc(2022, 12, 31));
  });

  test('只读相邻文件，最多查到次年末；1900..2100 硬边界外不读', () async {
    final years = <int>[];
    for (final from in [DateTime(1899, 12, 31), DateTime(2101)]) {
      final unsupported = await _find(from, {}, log: years);
      expect(unsupported.rest, isEmpty);
      expect(unsupported.work, isNull);
    }
    expect(years, isEmpty);
    final first = await _find(
        DateTime(1900),
        {
          1900: _year(1900, [('1900-01-01', '首日', false)]),
          1901: _year(1901, [('1901-01-01', '再补班', false)]),
          1902: _year(
              1902, [('1901-12-31', '邻年标记', true), ('1902-01-01', '界外', true)]),
        },
        log: years);
    expect(years, [1900, 1901, 1902]);
    expect(first.rest.single.date, DateTime.utc(1901, 12, 31));
    expect(first.openEnd, true);
    expect(first.through, DateTime.utc(1901, 12, 31));
    expect(first.firstGap, isNull);
    years.clear();
    final end = await _find(
        DateTime(2100, 12, 31),
        {
          2100: _year(2100, [('2100-12-31', '年末', true)]),
        },
        log: years);
    expect(end.openEnd, true);
    expect(end.work, isNull);
    expect(end.rest.single.date, DateTime.utc(2100, 12, 31));
    expect(years, [2099, 2100]);
  });

  testWidgets('真实公开入口：使用随包资源，仅点击查看才回传目标日', (t) async {
    final result = await _open(t, DateTime(2026, 12, 14));
    for (var n = 0; n < 100 && _rest.evaluate().isEmpty; n++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump();
    }
    expect(find.text('放假 · 元旦'), findsOneWidget);
    expect(find.text('补班 · 春节'), findsOneWidget);
    expect(find.text('距选中日 18 天'), findsOneWidget);
    expect(find.textContaining('连休 3 天'), findsOneWidget);
    expect(find.textContaining('月历更新后可能与此不同'), findsOneWidget);
    expect(result, isEmpty);
    await t.tap(_work);
    await t.pumpAndSettle();
    expect(result, [DateTime.utc(2027, 1, 31)]);
  });

  testWidgets('含当天，不把已过去的天数计入；支持键盘 Esc 无副作用', (t) async {
    final fake = _Bundle(example);
    final result = await _open(t, DateTime(2027, 2, 7, 20), bundle: fake);
    expect(find.text('选中日当天'), findsOneWidget);
    expect(find.textContaining('从选中日起还休 2 天'), findsOneWidget);
    expect(find.text('2027-02-07 周日'), findsOneWidget);
    expect(fake.requests, [
      for (final y in [2026, 2027, 2028, 2029]) 'assets/holidays/$y.json'
    ]);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(result, [null]);
  });

  testWidgets('缺年未确认尾日不报总天数，无标记无跳转，超范围无访问', (t) async {
    final partial = _Bundle({
      2026: _year(2026, [('2026-12-31', '假期', true)])
    });
    var result = await _open(t, DateTime(2026, 12, 31), bundle: partial);
    expect(find.textContaining('已标记至 2026-12-31'), findsOneWidget);
    expect(find.textContaining('资料不足'), findsOneWidget);
    expect(find.textContaining('还休'), findsNothing);
    expect(find.textContaining('连休'), findsNothing);
    expect(_work, findsNothing);
    await t.tap(_rest);
    await t.pumpAndSettle();
    expect(result, [DateTime.utc(2026, 12, 31)]);
    final empty = _Bundle({});
    result = await _open(t, DateTime(2028), bundle: empty);
    expect(find.textContaining('从 2028-01-01 起资料不足'), findsOneWidget);
    expect(_rest, findsNothing);
    expect(_work, findsNothing);
    await t.tapAt(const Offset(2, 2));
    await t.pumpAndSettle();
    expect(result, [null]);
    final unsupported = _Bundle({});
    result = await _open(t, DateTime(9999), bundle: unsupported);
    expect(unsupported.requests, isEmpty);
    expect(find.textContaining('超出查询范围'), findsOneWidget);
    await t.tap(find.byTooltip('关闭放假与补班'));
    await t.pumpAndSettle();
    expect(result, [null]);
  });

  testWidgets('加载期间取消，迟到结果不触发导航', (t) async {
    final gate = Completer<void>();
    final result =
        await _open(t, DateTime(2027), bundle: _Bundle(example, wait: gate));
    expect(find.textContaining('正在读取'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(result, [null]);
    gate.complete();
    await t.pumpAndSettle();
    expect(_route, findsNothing);
    expect(result, [null]);
    expect(t.takeException(), isNull);
  });

  for (final (size, count) in [
    (const Size(760, 406), 1),
    (const Size(360, 280), 2),
    (const Size(260, 180), 1),
  ]) {
    testWidgets('大字两倍尺寸 $size，Tab 到明确按钮再 Enter，不因打开而跳转', (t) async {
      final result = await _open(t, DateTime(2027, 1, 31),
          bundle: _Bundle(example), size: size, scale: 2);
      expect(find.text('选中日当天'), findsOneWidget);
      expect(result, isEmpty);
      for (var i = 0; i < count; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pumpAndSettle();
      }
      final label = count == 1 ? '查看放假日' : '查看补班日';
      expect(Focus.of(t.element(find.text(label))).hasFocus, isTrue);
      expect(find.text(label).hitTestable(), findsOneWidget);
      expect(result, isEmpty);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(result,
          [count == 1 ? DateTime.utc(2027, 2, 5) : DateTime.utc(2027, 1, 31)]);
      expect(t.takeException(), isNull);
    });
  }
}
