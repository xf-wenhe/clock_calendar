import 'dart:async';
import 'dart:io';

import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:clock_calendar_app/world_time/world_time.dart';
import 'package:clock_calendar_app/world_time/world_time_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = WorldTimeSource.channel;
const _china = 'China Standard Time';
const _london = 'GMT Standard Time';
const _ny = 'Eastern Standard Time';
const _la = 'Pacific Standard Time';
const _nepal = 'Nepal Standard Time';
final _messenger =
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
final _before = DateTime.utc(2026, 3, 8, 6, 30, 27, 55);
final _rounded = DateTime.utc(2026, 3, 8, 6, 30);

// Model a US spring transition, without using the host clock or time zone.
Map<String, int> _offsets(DateTime utc) => <String, int>{
      for (final city in worldCities) city.zone: 0,
      _china: 480,
      _ny: utc.isBefore(DateTime.utc(2026, 3, 8, 7)) ? -300 : -240,
      _la: -480,
      _nepal: 345,
    };

void _normalChannel([List<DateTime>? calls]) {
  _messenger.setMockMethodCallHandler(_channel, (call) async {
    expect(call.method, 'offsets');
    final utc =
        DateTime.fromMillisecondsSinceEpoch(call.arguments as int, isUtc: true);
    calls?.add(utc);
    return _offsets(utc);
  });
}

Finder _byKey(String name) => find.byKey(Key('world-$name'));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(finder);
    await tester.pump();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester, {
  DateTime Function()? now,
  Duration Function(DateTime)? localOffset,
  Size viewport = const Size(1120, 760),
  double scale = 1,
  bool publicEntry = false,
  String? initialCityKey,
  ValueChanged<String>? onCityChanged,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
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
                onPressed: () => publicEntry
                    ? showWorldTimeDialog(
                        context,
                        initialCityKey: initialCityKey,
                        onCityChanged: onCityChanged,
                      )
                    : showDialog<void>(
                        context: context,
                        builder: (_) => WorldTimeDialog(
                          initialCityKey: initialCityKey,
                          onCityChanged: onCityChanged,
                          now: now ?? () => _before,
                          localOffset:
                              localOffset ?? (_) => const Duration(hours: 8),
                        ),
                      ),
                child: const Text('打开'),
              )),
    ),
  ));
  await _tap(tester, find.text('打开'));
  expect(find.byKey(const Key('chrono-world-time-dialog')), findsOneWidget);
}

Future<void> _close(WidgetTester tester) async {
  await _tap(tester, find.byTooltip('关闭世界时钟'));
  expect(find.text('世界时钟'), findsNothing);
  expect(tester.takeException(), isNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => _messenger.setMockMethodCallHandler(_channel, null));

  test('city inventory exactly matches native allow-list', () {
    final zones = worldCities.map((c) => c.zone).toSet();
    expect(zones.length, worldCities.length,
        reason: 'Each zone is a persisted city key; use distinct IDs before '
            'adding another city in the same Windows zone.');
    expect(zones.every(isWorldTimeCityKey), isTrue);
    for (final invalid in [
      null,
      '',
      '上海',
      'nyc',
      'America/New_York',
      'eastern standard time',
      '$_ny '
    ]) {
      expect(isWorldTimeCityKey(invalid), isFalse,
          reason: 'invalid city key: $invalid');
    }
    expect(worldCities.map((c) => c.name).toSet().length, worldCities.length);
    final header = File('windows/runner/world_time.h').readAsStringSync();
    final native = RegExp(r'L"([^"]+)"').allMatches(header).map((m) => m[1]);
    expect(zones, unorderedEquals(native));
    expect(_channel.name, 'clock_calendar_app/world_time');
  });

  testWidgets(
      'explicit selection survives reopening but the frozen preview and query do not',
      (tester) async {
    final calls = <DateTime>[];
    final saved = <String>[];
    _normalChannel(calls);
    await _open(tester, onCityChanged: saved.add);
    expect(find.text('伦敦'), findsNWidgets(2));
    await _tap(tester, _byKey('city-$_london'));
    await tester.enterText(_byKey('search'), 'new york');
    await tester.pump();
    expect(saved, isEmpty);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(saved, [_ny]);
    await _tap(tester, _byKey('city-$_ny'));
    await _tap(tester, _byKey('step-60'));
    expect(find.text('03:30'), findsNWidgets(2));
    expect(calls.last, DateTime.utc(2026, 3, 8, 7, 30));
    await _close(tester);
    expect(saved, [_ny]);

    // Simulate the caller passing only the previously selected zone forward.
    final now = DateTime.utc(2026, 3, 10, 1, 1);
    await _open(tester,
        now: () => now, initialCityKey: saved.last, onCityChanged: saved.add);
    expect(calls.last, now);
    expect(find.text('纽约'), findsNWidgets(2));
    expect(find.text('21:01'), findsNWidgets(2));
    expect(find.text('实时'), findsOneWidget);
    expect(_byKey('now'), findsNothing);
    expect(
        tester.widget<TextField>(_byKey('search')).controller!.text, isEmpty);
    expect(_byKey('city-$_london'), findsOneWidget);
    await _tap(tester, _byKey('step-15'));
    await _tap(tester, _byKey('now'));
    expect(saved, [_ny]);
    await _close(tester);
  });

  testWidgets(
      'unknown or absent stored IDs choose the original local-zone default without writes',
      (tester) async {
    final saved = <String>[];
    _normalChannel();
    for (final local in [480, 345]) {
      for (final key in [null, 'unknown', 'new york', '$_ny ']) {
        await _open(tester,
            localOffset: (_) => Duration(minutes: local),
            initialCityKey: key,
            onCityChanged: saved.add);
        expect(find.text(local == 480 ? '伦敦' : '北京'), findsNWidgets(2));
        await _close(tester);
      }
    }
    expect(saved, isEmpty);
  });

  testWidgets(
      'public dialog forwards the requested key and reports only a new deliberate tap',
      (tester) async {
    final saved = <String>[];
    _normalChannel();
    await _open(tester,
        publicEntry: true, initialCityKey: _la, onCityChanged: saved.add);
    expect(find.text('洛杉矶'), findsNWidgets(2));
    await _tap(tester, _byKey('city-$_la'));
    expect(saved, isEmpty);
    await _tap(tester, _byKey('city-$_nepal'));
    await _tap(tester, _byKey('city-$_nepal'));
    expect(saved, [_nepal]);
    await _close(tester);
  });

  testWidgets(
      'a temporarily missing zone cannot overwrite the saved comparison on retry',
      (tester) async {
    final saved = <String>[];
    _messenger.setMockMethodCallHandler(_channel, (_) async => {_china: 480});
    await _open(tester, initialCityKey: _ny, onCityChanged: saved.add);
    expect(find.text('纽约'), findsNWidgets(2));
    expect(find.text('时区不可用'), findsOneWidget);
    _normalChannel();
    await _tap(tester, find.text('重试'));
    expect(find.text('01:30'), findsNWidgets(2));
    expect(saved, isEmpty);
    await _close(tester);
  });

  test('search handles aliases, spaces, pinyin, names, and empty strings', () {
    List<String> search(String value) =>
        worldCities.where((c) => c.matches(value)).map((c) => c.name).toList();
    expect(search(' new   YORK '), ['纽约']);
    expect(search('上海'), ['北京']);
    expect(search('中国'), ['北京']);
    expect(search('LoS anGeLes'), ['洛杉矶']);
    expect(search('xInDeLi'), ['新德里']);
    expect(search('São Paulo'), ['圣保罗']);
    expect(search('美国'), ['纽约', '芝加哥', '洛杉矶']);
    expect(search('US'), ['纽约', '芝加哥', '洛杉矶']);
    expect(search('  '), hasLength(worldCities.length));
    expect(search('未知城市'), isEmpty);
    expect(search('京上'), isEmpty);
  });

  test('day comparison handles leap day, year and international date line', () {
    final zero = DateTime.utc(2024, 3, 1, 0, 1);
    final utc = CityReading(zero, 0);
    final la = CityReading(zero, -480);
    expect(la.date, '2024-02-29');
    expect(la.clock, '16:01');
    expect(la.day, '2月29日 周四');
    expect(la.offset, 'UTC-08:00');
    expect(la.relativeDay(utc), '前一天');
    expect(utc.relativeDay(la), '后一天');
    final pivot = DateTime.utc(2026, 12, 31, 11, 30);
    final west = CityReading(pivot, -720);
    final east = CityReading(pivot, 840);
    expect(east.date, '2027-01-01');
    expect(east.relativeDay(west), '后 2 天');
    expect(west.relativeDay(east), '前 2 天');
    expect(east.difference(west), '比本机快 26 小时');
  });

  test('minute offsets and repeated DST hour copy unambiguously', () {
    final nepal = CityReading(_rounded, 345);
    final india = CityReading(_rounded, 330);
    expect(nepal.copyText, '2026-03-08 12:15 (UTC+05:45)');
    expect(nepal.difference(india), '比本机快 15 分钟');
    expect(india.difference(nepal), '比本机慢 15 分钟');
    expect(india.difference(CityReading(_rounded, 480)), '比本机慢 2 小时 30 分钟');
    expect(nepal.difference(nepal), '与本机同一时间');
    final first = CityReading(DateTime.utc(2026, 11, 1, 5, 30), -240);
    final second = CityReading(DateTime.utc(2026, 11, 1, 6, 30), -300);
    expect(first.clock, second.clock);
    expect(first.offset, 'UTC-04:00');
    expect(second.offset, 'UTC-05:00');
    expect(first.copyText, isNot(second.copyText));
  });

  testWidgets('channel consumes only known, in-range, integer offsets',
      (tester) async {
    _messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.arguments, _before.millisecondsSinceEpoch);
      return <String, Object?>{
        _china: 480,
        _london: 0,
        _ny: -721,
        _la: 841,
        _nepal: 345.0,
        'Tokyo Standard Time': '540',
        'India Standard Time': null,
        'Unknown': 480,
      };
    });
    expect(await WorldTimeSource.offsets(_before), {_china: 480, _london: 0});
    _messenger.setMockMethodCallHandler(_channel, (_) async => 480);
    expect(await WorldTimeSource.offsets(_before), isEmpty);
    _messenger.setMockMethodCallHandler(_channel,
        (_) async => throw PlatformException(code: 'invalid_instant'));
    expect(await WorldTimeSource.offsets(_before), isEmpty);
  });

  testWidgets('public entry/close and no native handler fall back with warning',
      (tester) async {
    _messenger.setMockMethodCallHandler(
        _channel, (_) async => throw MissingPluginException());
    await _open(tester, publicEntry: true);
    expect(find.text('未读到 Windows 时区，仅显示本机时间。'), findsOneWidget);
    expect(tester.widget<TextButton>(_byKey('copy')).onPressed, isNull);
    await _close(tester);
  });

  testWidgets(
      'search, keyboard submit, DST jump, pinned preview and live reset',
      (tester) async {
    var now = _before;
    final calls = <DateTime>[];
    _normalChannel(calls);
    await _open(tester, now: () => now);
    expect(calls, [_rounded]);
    expect(find.text('当前 · 24 小时制'), findsOneWidget);
    expect(find.text('14:30'), findsWidgets);
    expect(find.text('伦敦'), findsNWidgets(2));
    await tester.enterText(_byKey('search'), 'NEW york');
    await tester.pump();
    expect(_byKey('city-$_ny'), findsOneWidget);
    expect(_byKey('city-$_la'), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('纽约'), findsNWidgets(2));
    expect(find.text('01:30'), findsNWidgets(2));
    await _tap(tester, _byKey('step-60'));
    expect(calls.last, DateTime.utc(2026, 3, 8, 7, 30));
    expect(find.text('03:30'), findsNWidgets(2));
    expect(find.text('同日 · 比本机慢 12 小时'), findsOneWidget);
    expect(find.text('UTC-04:00'), findsNWidgets(2));
    now = DateTime.utc(2026, 3, 10, 1, 1);
    await tester.pump(const Duration(minutes: 2));
    expect(calls, hasLength(2));
    expect(find.text('03:30'), findsNWidgets(2));
    await _tap(tester, _byKey('now'));
    expect(calls.last, now);
    expect(find.text('21:01'), findsNWidgets(2));
    expect(find.text('前一天 · 比本机慢 12 小时'), findsOneWidget);
    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(calls.last, now);
    expect(find.text('21:02'), findsNWidgets(2));
    await _close(tester);
  });

  testWidgets('only explicit copy writes both dates, times and UTC offsets',
      (tester) async {
    _normalChannel();
    final writes = <String>[];
    _messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        _messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await _open(tester);
    await _tap(tester, _byKey('city-$_la'));
    expect(find.text('前一天 · 比本机慢 16 小时'), findsOneWidget);
    expect(writes, isEmpty);
    await _tap(tester, _byKey('copy'));
    expect(writes,
        ['本机 2026-03-08 14:30 (UTC+08:00)\n洛杉矶 2026-03-07 22:30 (UTC-08:00)']);
    expect(find.text('已复制两地时间'), findsOneWidget);
    await _tap(tester, _byKey('step-15'));
    expect(find.text('已复制两地时间'), findsNothing);
    expect(writes, hasLength(1));
    await _close(tester);
  });

  testWidgets('clipboard denial gives feedback without affecting comparison',
      (tester) async {
    _normalChannel();
    var missing = false;
    _messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        if (missing) throw MissingPluginException('fixture missing clipboard');
        throw PlatformException(code: 'unavailable');
      }
      return null;
    });
    addTearDown(() =>
        _messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await _open(tester);
    await _tap(tester, _byKey('copy'));
    expect(find.text('未能写入剪贴板，请重试'), findsOneWidget);
    expect(find.text('已复制两地时间'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('未能写入剪贴板，请重试'), findsNothing);
    expect(find.text('同日 · 比本机慢 8 小时'), findsOneWidget);
    missing = true;
    await _tap(tester, _byKey('copy'));
    expect(find.text('未能写入剪贴板，请重试'), findsOneWidget);
    expect(find.text('已复制两地时间'), findsNothing);
    await _close(tester);
  });

  testWidgets(
      'partial tables, retries and timeout never synthesize absent city',
      (tester) async {
    final slow = Completer<Map<String, int>>();
    _messenger.setMockMethodCallHandler(_channel, (_) => slow.future);
    await _open(tester);
    expect(find.text('正在读取…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('未读到 Windows 时区，仅显示本机时间。'), findsOneWidget);
    _messenger.setMockMethodCallHandler(_channel, (_) async => {_china: 480});
    await _tap(tester, find.text('重试'));
    slow.complete({_london: 60});
    await tester.pumpAndSettle();
    expect(find.text('部分城市缺少时区数据，不显示估算时间。'), findsOneWidget);
    expect(find.text('时区不可用'), findsOneWidget);
    expect(tester.widget<TextButton>(_byKey('copy')).onPressed, isNull);
    _normalChannel();
    await _tap(tester, find.text('重试'));
    expect(find.text('重试'), findsNothing);
    expect(tester.widget<TextButton>(_byKey('copy')).onPressed, isNotNull);
    await _close(tester);
  });

  testWidgets('late replies cannot overwrite newer time or closed dialog',
      (tester) async {
    final first = Completer<Map<String, int>>();
    final last = Completer<Map<String, int>>();
    var call = 0;
    _messenger.setMockMethodCallHandler(_channel, (_) {
      call++;
      if (call == 1) return first.future;
      if (call == 2) return Future.value({_london: 60});
      return last.future;
    });
    await _open(tester);
    await _tap(tester, _byKey('step-15'));
    first.complete({_london: 0});
    await tester.pumpAndSettle();
    expect(find.text('07:45'), findsNWidgets(2));
    expect(find.text('06:45'), findsNothing);
    await _tap(tester, _byKey('step--15'));
    await _close(tester);
    last.complete({_london: 0});
    await tester.pump(const Duration(seconds: 10));
    expect(call, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bounds and live changes to the host zone', (tester) async {
    var now = DateTime.utc(1970);
    var hours = 0;
    _normalChannel();
    await _open(tester,
        now: () => now, localOffset: (_) => Duration(hours: hours));
    expect(find.text('北京'), findsNWidgets(2));
    expect(tester.widget<OutlinedButton>(_byKey('step--15')).onPressed, isNull);
    hours = -8;
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('1969年12月31日 周三'), findsOneWidget);
    now = DateTime.utc(2100, 12, 31, 23, 59);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(_byKey('step-15')).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(_byKey('step-60')).onPressed, isNull);
    expect(
        tester.widget<OutlinedButton>(_byKey('step-1440')).onPressed, isNull);
    await _close(tester);
  });

  test('strict civil-time entry rejects normalized dates and malformed clocks',
      () {
    expect(WorldTimeInput.parse(' 2024-02-29 04:07 '),
        DateTime.utc(2024, 2, 29, 4, 7));
    expect(
        WorldTimeInput.parse('2026/3/8 9:30'), DateTime.utc(2026, 3, 8, 9, 30));
    expect(
        WorldTimeInput.parse('2026年3月8日9：30'), DateTime.utc(2026, 3, 8, 9, 30));
    for (final sample in [
      '',
      '2101-01-01 00:00',
      '1969-12-31 23:59',
      '2023-02-29 00:00',
      '2024-04-31 12:00',
      '2026-12-12 24:00',
      '2026-12-12 23:60',
      '2026-02-02 01:30 UTC',
      '2026-00-03 12:50',
    ]) {
      expect(WorldTimeInput.parse(sample), isNull, reason: sample);
    }
  });

  test('roundtrip conversion recognizes fractional shifts and DST gaps/folds',
      () {
    int nepal(DateTime _) => 345;
    int gap(DateTime d) =>
        d.isBefore(DateTime.utc(2026, 3, 8, 7)) ? -300 : -240;
    int fold(DateTime d) =>
        d.isBefore(DateTime.utc(2026, 11, 1, 6)) ? -240 : -300;
    int halfFold(DateTime d) =>
        d.isBefore(DateTime.utc(2026, 4, 4, 15)) ? 660 : 630;
    expect(WorldTimeInput.matches(DateTime.utc(2027, 1, 1, 0, 15), nepal),
        [DateTime.utc(2026, 12, 31, 18, 30)]);
    expect(
        WorldTimeInput.matches(DateTime.utc(2026, 3, 8, 2, 30), gap), isEmpty);
    expect(WorldTimeInput.matches(DateTime.utc(2026, 3, 8, 3), gap),
        [DateTime.utc(2026, 3, 8, 7)]);
    expect(WorldTimeInput.matches(DateTime.utc(2026, 11, 1, 1, 30), fold),
        [DateTime.utc(2026, 11, 1, 5, 30), DateTime.utc(2026, 11, 1, 6, 30)]);
    expect(WorldTimeInput.matches(DateTime.utc(2026, 4, 5, 1, 45), halfFold),
        [DateTime.utc(2026, 4, 4, 14, 45), DateTime.utc(2026, 4, 4, 15, 15)]);
  });

  testWidgets(
      'choose date and time, reject typos and out of range, cancel safely',
      (tester) async {
    final calls = <DateTime>[];
    _normalChannel(calls);
    await _open(tester);
    await _tap(tester, _byKey('choose'));
    expect(tester.widget<TextField>(_byKey('moment')).controller!.text,
        '2026-03-08 14:30');
    await tester.enterText(_byKey('moment'), '2026-02-29 12:50');
    await _tap(tester, _byKey('preview'));
    expect(find.textContaining('请输入 1970'), findsOneWidget);
    await tester.enterText(_byKey('moment'), '1970-01-01 00:30');
    await _tap(tester, _byKey('preview'));
    expect(find.textContaining('超出 1970'), findsOneWidget);
    expect(calls, [_rounded]);
    await tester.enterText(_byKey('moment'), '2027-01-01 00:35');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(calls.last, DateTime.utc(2026, 12, 31, 16, 35));
    expect(find.text('2027年1月1日 周五'), findsOneWidget);
    expect(find.text('2026年12月31日 周四'), findsOneWidget);
    await _tap(tester, _byKey('choose'));
    await _tap(tester, find.text('取消'));
    expect(calls, hasLength(2));
    await _close(tester);
  });

  testWidgets('local DST gap cannot silently jump to a different time',
      (tester) async {
    final calls = <DateTime>[];
    _normalChannel(calls);
    await _open(tester,
        localOffset: (t) => Duration(minutes: _offsets(t)[_ny]!));
    await _tap(tester, _byKey('choose'));
    await tester.enterText(_byKey('moment'), '2026-03-08 02:30');
    await _tap(tester, _byKey('preview'));
    expect(find.text('本机时区跳过了这个时刻，请换个时间。'), findsOneWidget);
    expect(calls, [_rounded]);
    await tester.enterText(_byKey('moment'), '2026-03-08 03:30');
    await _tap(tester, _byKey('preview'));
    expect(calls.last, DateTime.utc(2026, 3, 8, 7, 30));
    await _close(tester);
  });

  testWidgets('repeated local hour offers both offsets and uses chosen UTC',
      (tester) async {
    final calls = <DateTime>[];
    _normalChannel(calls);
    await _open(tester,
        localOffset: (t) => Duration(
            hours: t.isBefore(DateTime.utc(2026, 11, 1, 6)) ? -4 : -5));
    for (final occurrence in [1, 0]) {
      await _tap(tester, _byKey('choose'));
      await tester.enterText(_byKey('moment'), '2026-11-01 01:30');
      await _tap(tester, _byKey('preview'));
      expect(find.text('第 1 次 · UTC-04:00'), findsOneWidget);
      expect(find.text('第 2 次 · UTC-05:00'), findsOneWidget);
      await _tap(tester, _byKey('occurrence-$occurrence'));
      expect(calls.last, DateTime.utc(2026, 11, 1, 5 + occurrence, 30));
    }
    await _close(tester);
  });

  testWidgets('compact validation scrolls the reason above the fixed actions',
      (tester) async {
    _normalChannel();
    await _open(tester, viewport: const Size(360, 300), scale: 2);
    await _tap(tester, _byKey('choose'));
    await tester.enterText(_byKey('moment'), '2026年2月29日9：30');
    await _tap(tester, _byKey('preview'));
    final error = find.textContaining('请输入 1970');
    expect(error, findsOneWidget);
    expect(tester.getBottomLeft(error).dy,
        lessThanOrEqualTo(tester.getTopLeft(_byKey('preview')).dy));
    await _tap(tester, find.text('取消'));
    await _close(tester);
  });

  testWidgets(
      'compact fold can reach second occurrence and return to live mode',
      (tester) async {
    final calls = <DateTime>[];
    _normalChannel(calls);
    await _open(
      tester,
      viewport: const Size(360, 300),
      scale: 2,
      localOffset: (t) =>
          Duration(hours: t.isBefore(DateTime.utc(2026, 11, 1, 6)) ? -4 : -5),
    );
    await _tap(tester, _byKey('choose'));
    await tester.enterText(_byKey('moment'), '2026年11月1日1：30');
    await _tap(tester, _byKey('preview'));
    await _tap(tester, _byKey('occurrence-1'));
    expect(calls.last, DateTime.utc(2026, 11, 1, 6, 30));
    await _tap(tester, find.byTooltip('回到现在'));
    expect(calls.last, _rounded);
    await _close(tester);
  });

  for (final layout in const [
    (760.0, 420.0, 1.5),
    (360.0, 300.0, 2.0),
    (320.0, 230.0, 1.0)
  ]) {
    testWidgets(
        'compact/large text layout $layout supports last city and clear',
        (tester) async {
      _normalChannel();
      await _open(tester,
          viewport: Size(layout.$1, layout.$2), scale: layout.$3);
      await _tap(tester, _byKey('city-New Zealand Standard Time'));
      expect(find.text('奥克兰'), findsNWidgets(2));
      await _tap(tester, _byKey('step-1440'));
      expect(_byKey('now'), findsOneWidget);
      await _tap(tester, _byKey('choose'));
      await tester.enterText(_byKey('moment'), '2026-10-15 12:34');
      await _tap(tester, _byKey('preview'));
      expect(find.text('12:34'), findsWidgets);
      await _tap(tester, _byKey('now'));
      await tester.ensureVisible(_byKey('search'));
      await tester.enterText(_byKey('search'), 'nothinghere');
      await tester.pumpAndSettle();
      expect(find.textContaining('没有匹配的城市'), findsOneWidget);
      await _tap(tester, find.byTooltip('清空城市搜索'));
      expect(_byKey('city-$_china'), findsOneWidget);
      await _close(tester);
    });
  }
}
