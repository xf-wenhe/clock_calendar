import 'dart:ui' as ui;

import 'package:clock_calendar_app/pomodoro/pomodoro_controller.dart';
import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:clock_calendar_app/timing/countdown_controller.dart';
import 'package:clock_calendar_app/timing/countdown_core.dart';
import 'package:clock_calendar_app/timing/stopwatch_controller.dart';
import 'package:clock_calendar_app/timing/stopwatch_core.dart';
import 'package:clock_calendar_app/widgets/timer_capsule.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void _size(WidgetTester t, {double scale = 1}) {
  t.view.devicePixelRatio = scale;
  t.view.physicalSize = const Size(360, 100) * scale;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Widget _host(
  CountdownController countdown,
  StopwatchController? watch, {
  bool active = true,
  bool enabled = true,
  bool preferStopwatch = true,
  PomodoroController? focus,
  VoidCallback? expand,
  Key? boundary,
}) =>
    MaterialApp(
      theme: GlassTheme.light,
      home: TickerMode(
        enabled: active,
        child: RepaintBoundary(
          key: boundary,
          child: ColoredBox(
            color: const Color(0xFF613BA7),
            child: TimerCapsule(
              countdown: countdown,
              stopwatch: watch,
              preferStopwatch: preferStopwatch,
              pomodoro: focus,
              preferPomodoro: focus != null,
              controlsEnabled: enabled,
              onExpand: expand ?? () {},
            ),
          ),
        ),
      ),
    );

Future<void> _tap(WidgetTester t, String tooltip) async {
  await t.tap(find.byTooltip(tooltip));
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final font in [
      (GlassTheme.bodyFontFamily, 'assets/fonts/NotoSansSC-VF.ttf'),
      (GlassTheme.clockFontFamily, 'assets/fonts/CascadiaMono.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final loader = FontLoader(font.$1)..addFont(rootBundle.load(font.$2));
      await loader.load();
    }
  });
  late int now;
  late StopwatchController watch;
  late CountdownController countdown;
  setUp(() {
    now = 0;
    watch = StopwatchController(now: () => now);
    countdown = CountdownController(now: () => now, autoTick: false);
  });
  tearDown(() {
    watch.dispose();
    countdown.dispose();
  });

  testWidgets('开始、计圈、暂停、继续和展开复用同一秒表，不改变并行倒计时', (t) async {
    _size(t);
    var expanded = 0;
    countdown.start();
    await t.pumpWidget(_host(countdown, watch, expand: () => expanded++));
    expect(find.text('秒表'), findsOneWidget);
    expect(find.text('00:00:00.00'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await _tap(t, '计圈');
    expect(watch.state.laps, isEmpty);
    await _tap(t, '开始');
    now = 1239;
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('00:00:01.23'), findsOneWidget);
    await _tap(t, '计圈');
    expect(watch.state.laps, [1239]);
    expect(find.textContaining('已计 1 圈'), findsOneWidget);
    now = 2521;
    await _tap(t, '暂停');
    expect(watch.state.status, StopwatchStatus.paused);
    now = 8000;
    await _tap(t, '计圈');
    expect(watch.state.lapDurations, [1239, 1282]);
    await _tap(t, '继续');
    now = 8350;
    await _tap(t, '展开');
    expect(expanded, 1);
    expect(watch.elapsedMs, 2871);
    expect(countdown.state.status, CountdownStatus.running);
    expect(countdown.remainingMs, 1500000 - now);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('载入时禁用计时与计圈但不禁用展开，隐藏时停止刷新但不停止计时', (t) async {
    _size(t);
    var expanded = 0;
    await t.pumpWidget(
        _host(countdown, watch, enabled: false, expand: () => expanded++));
    await _tap(t, '开始');
    expect(watch.state.status, StopwatchStatus.idle);
    watch.start();
    await t.pump();
    now = 1800;
    await _tap(t, '暂停');
    await _tap(t, '计圈');
    expect(watch.state.status, StopwatchStatus.running);
    expect(watch.state.laps, isEmpty);
    await _tap(t, '展开');
    expect(expanded, 1);
    await t.pumpWidget(_host(countdown, watch, active: false));
    expect(find.text('00:00:01.80'), findsOneWidget);
    now = 86399999;
    await t.pump(const Duration(minutes: 1));
    expect(find.text('00:00:01.80'), findsOneWidget);
    await t.pumpWidget(_host(countdown, watch));
    expect(find.text('23:59:59.99'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('切换运行中的控制器和可选模式时，恢复正确刷新周期和操作目标', (t) async {
    _size(t);
    final focus = PomodoroController(autoTick: false);
    final other = StopwatchController(now: () => now);
    addTearDown(focus.dispose);
    addTearDown(other.dispose);
    countdown.start();
    watch.start();
    await t.pumpWidget(_host(countdown, watch, preferStopwatch: false));
    expect(find.text('倒计时'), findsOneWidget);
    await t.pumpWidget(_host(countdown, watch, focus: focus));
    now = 77;
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('00:00:00.07'), findsOneWidget);
    await t.pumpWidget(_host(countdown, other));
    await _tap(t, '开始');
    now = 99;
    await _tap(t, '计圈');
    expect(other.state.laps, [22]);
    expect(watch.state.laps, isEmpty);
    await t.pumpWidget(_host(countdown, null, focus: focus));
    expect(find.text('专注'), findsOneWidget);
    expect(find.byTooltip('计圈'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await t.pumpWidget(_host(countdown, null));
    expect(find.text('倒计时'), findsOneWidget);
    await _tap(t, '暂停');
    expect(countdown.state.status, CountdownStatus.paused);
    expect(watch.state.status, StopwatchStatus.running);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Tab 与 Enter 可依次操作开始、计圈和展开', (t) async {
    _size(t);
    var expanded = 0;
    await t.pumpWidget(_host(countdown, watch, expand: () => expanded++));
    Future<void> next() async {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
    }

    await next();
    expect(watch.state.status, StopwatchStatus.running);
    now = 1290;
    await next();
    expect(watch.state.laps, [1290]);
    await next();
    expect(expanded, 1);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final scale in [1.0, 1.25, 1.5, 2.0]) {
    testWidgets('360×100、$scale 倍文字与 DPI：长读数不裁切、没有黄线、保留圆角', (t) async {
      _size(t, scale: scale);
      final frame = GlobalKey();
      watch.start();
      now = 100 * 3600000 + 59000 + 990;
      watch.lap();
      await t.pumpWidget(_host(countdown, watch, boundary: frame));
      await t.pump(const Duration(milliseconds: 200));
      expect(t.takeException(), isNull);
      final time = t.renderObject<RenderParagraph>(find.text('100:00:59.99'));
      final top = time.localToGlobal(Offset.zero);
      final end = time.localToGlobal(time.size.bottomRight(Offset.zero));
      expect(end.dx, lessThan(t.getTopLeft(find.byTooltip('暂停')).dx));
      expect(end.dy - top.dy, greaterThan(17));
      expect(end.dy, lessThanOrEqualTo(90));
      final target =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final metrics = (await t.runAsync(() async {
        final image = await target.toImage(pixelRatio: scale);
        try {
          final rgba =
              (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
                  .buffer
                  .asUint8List();
          var yellow = 0, dark = 0, outerMiss = 0;
          for (var y = 0; y < image.height; y++) {
            for (var x = 0; x < image.width; x++) {
              final index = (y * image.width + x) * 4;
              final r = rgba[index], g = rgba[index + 1], b = rgba[index + 2];
              if (r > 200 && g > 175 && b < 96) {
                yellow++;
              }
              if (y > top.dy * scale &&
                  y < end.dy * scale &&
                  x < end.dx * scale &&
                  r < 85 &&
                  g < 110 &&
                  b < 150) {
                dark++;
              }
              final dx = x < image.width / 2 ? x : image.width - 1 - x;
              final dy = y < image.height / 2 ? y : image.height - 1 - y;
              if (dx + dy < 5 * scale &&
                  !(r == 0x61 && g == 0x3B && b == 0xA7)) {
                outerMiss++;
              }
            }
          }
          return (yellow, dark, outerMiss);
        } finally {
          image.dispose();
        }
      }))!;
      expect(metrics.$1, 0);
      expect(metrics.$2, greaterThan(100));
      expect(metrics.$3, 0);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
