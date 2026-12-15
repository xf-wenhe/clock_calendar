import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:clock_calendar_app/timing/stopwatch_controller.dart';
import 'package:clock_calendar_app/timing/stopwatch_core.dart';
import 'package:clock_calendar_app/widgets/clock_widget.dart';
import 'package:clock_calendar_app/widgets/clock_workspace.dart';
import 'package:clock_calendar_app/widgets/stopwatch_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _capture = String.fromEnvironment('CHRONO_STOPWATCH_PREVIEW');
void main() {
  late int now;
  late StopwatchController watch;
  late List<String> writes;
  late bool denied;
  Completer<void>? wait;
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  setUp(() {
    now = 0;
    watch = StopwatchController(now: () => now);
    denied = false;
    wait = null;
    writes = [];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final text = (call.arguments as Map)['text'] as String;
        writes.add(text);
        if (denied) throw PlatformException(code: 'denied');
        if (wait != null) await wait!.future;
      }
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    watch.dispose();
  });

  // No Scaffold: the real Windows shell hosts its pages in Material.
  Widget view(
          {bool visible = true, bool workspace = false, double scale = 1}) =>
      MaterialApp(
          theme: GlassTheme.light,
          home: Builder(builder: (context) {
            final stopwatch = StopwatchView(controller: watch);
            return MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: TickerMode(
                    enabled: visible,
                    child: workspace
                        ? ClockWorkspace(
                            clock: const SizedBox.shrink(),
                            calendar: const SizedBox.shrink(),
                            stopwatch: stopwatch,
                            showStopwatch: true)
                        : Material(child: stopwatch)));
          }));
  Future<void> tap(WidgetTester t, String label) async {
    await t.tap(find.text(label));
    await t.pump();
  }

  testWidgets('千圈下 50ms 只刷新数字，旧圈列表不重建；新增一圈且不丢滚动位置', (t) async {
    watch.start();
    for (int index = 0; index < 1000; index++) {
      now += 120;
      watch.lap();
    }
    await t.pumpWidget(view());
    final row = find.text('第 1000 圈');
    final old = t.widget<Text>(row);
    expect(find.text('第 1 圈'), findsNothing);
    now += 50;
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('00:02:00.05'), findsOneWidget);
    expect(t.widget<Text>(row), same(old));
    await tap(t, '计圈');
    expect(watch.state.laps, hasLength(1001));
    expect(find.text('第 1001 圈'), findsOneWidget);
    expect(row, findsOneWidget);
    expect(find.text('第 1002 圈'), findsNothing);
    final scroll = t.state<ScrollableState>(find.byType(Scrollable));
    await t.drag(find.byType(ListView), const Offset(0, -280));
    await t.pump(const Duration(seconds: 2));
    final before = scroll.position.pixels;
    expect(before, greaterThan(100));
    now += 500;
    await t.pump(const Duration(milliseconds: 500));
    expect(scroll.position.pixels, closeTo(before, .1));
    expect(writes, isEmpty);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('百小时大字下秒表不溢出，短窗切换后主按钮、圈数与复制都可点', (t) async {
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    watch.start();
    now = const Duration(hours: 123, minutes: 9, seconds: 11, milliseconds: 789)
        .inMilliseconds;
    watch.lap();
    for (final (w, h, dpr, scale) in const [
      (381, 460, 2.0, 2.0),
      (806, 406, 1.5, 2.0),
      (720, 474, 1.25, 1.5),
      (760, 406, 1.0, 1.0),
      (1120, 680, 1.25, 1.0)
    ]) {
      final note = '$w×$h / $dpr / $scale';
      t.view.devicePixelRatio = dpr;
      t.view.physicalSize = Size(w * dpr, h * dpr);
      await t.pumpWidget(view(scale: scale, workspace: true));
      await t.pump();
      expect(t.takeException(), isNull, reason: note);
      expect(find.text('123:09:11.78'), findsOneWidget, reason: note);
      for (final label in ['暂停', '计圈', '重置', '复制圈记录']) {
        expect(find.text(label).hitTestable(), findsOneWidget,
            reason: '$label $note');
      }
      expect(find.text('第 1 圈'), findsOneWidget, reason: note);
    }
    expect(writes, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('启动、计圈、暂停、再计圈、重开后仅点击复制才按时间顺序写入 TSV', (t) async {
    await t.pumpWidget(view());
    expect(find.text('复制圈记录'), findsNothing);
    await tap(t, '开始');
    now = 1239;
    await tap(t, '计圈');
    now = 2521;
    await tap(t, '暂停');
    now = 8000;
    await tap(t, '计圈');
    expect(watch.state.status, StopwatchStatus.paused);
    expect(watch.state.laps, [1239, 2521]);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(view());
    expect(t.getTopLeft(find.text('第 2 圈')).dy,
        lessThan(t.getTopLeft(find.text('第 1 圈')).dy));
    expect(writes, isEmpty);
    await tap(t, '复制圈记录');
    expect(writes, [
      '圈次\t单圈\t累计\r\n1\t00:00:01.239\t00:00:01.239\r\n2\t00:00:01.282\t00:00:02.521'
    ]);
    expect(find.text('已复制 2 圈'), findsOneWidget);
    expect(watch.state.status, StopwatchStatus.paused);
    expect(watch.state.laps, [1239, 2521]);
    await tap(t, '继续');
    now = 8001;
    expect(watch.elapsedMs, 2522);
    await tap(t, '重置');
    expect(find.text('复制圈记录'), findsNothing);
    expect(find.text('已复制 2 圈'), findsNothing);
    expect(writes, hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('剪贴板平台无实现不误报成功，通道恢复后再点才重试', (t) async {
    // A missing handler replies with *no envelope*. A successful void method
    // replies with a success envelope containing null. Simulate both at the
    // messenger boundary, without ever consulting the system clipboard.
    const channel = SystemChannels.platform;
    final calls = <String>[];
    var missing = true;
    messenger.setMockMessageHandler(channel.name, (bytes) async {
      final call = channel.codec.decodeMethodCall(bytes!);
      if (call.method.startsWith('Clipboard.')) calls.add(call.method);
      if (call.method == 'Clipboard.setData') {
        if (missing) return null;
        writes.add((call.arguments as Map)['text'] as String);
      }
      return channel.codec.encodeSuccessEnvelope(null);
    });
    watch.start();
    now = 1092;
    watch.lap();
    watch.pause();
    await t.pumpWidget(view());
    expect(calls, isEmpty);
    await tap(t, '复制圈记录');
    expect(calls, ['Clipboard.setData']);
    expect(writes, isEmpty);
    expect(find.text('已复制 1 圈'), findsNothing);
    expect(find.text('复制失败，请重试'), findsOneWidget);
    expect(t.takeException(), isNull);
    missing = false;
    await t.pump(const Duration(seconds: 6));
    expect(calls, hasLength(1));
    expect(find.text('复制失败，请重试'), findsNothing);
    await tap(t, '复制圈记录');
    expect(calls, ['Clipboard.setData', 'Clipboard.setData']);
    expect(writes, ['圈次\t单圈\t累计\r\n1\t00:00:01.092\t00:00:01.092']);
    expect(find.text('已复制 1 圈'), findsOneWidget);
    expect(watch.state.laps, [1092]);
    expect(watch.state.status, StopwatchStatus.paused);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('剪贴板拒绝后在页面反馈，可以重试，百小时不回绕', (t) async {
    watch.start();
    now = const Duration(hours: 129, minutes: 7, seconds: 3, milliseconds: 4)
        .inMilliseconds;
    watch.lap();
    await t.pumpWidget(view());
    denied = true;
    await tap(t, '复制圈记录');
    expect(find.textContaining('复制失败'), findsOneWidget);
    expect(t.takeException(), isNull);
    denied = false;
    await tap(t, '复制圈记录');
    expect(writes, hasLength(2));
    expect(writes.last, '圈次\t单圈\t累计\r\n1\t129:07:03.004\t129:07:03.004');
    expect(find.text('已复制 1 圈'), findsOneWidget);
    expect(find.textContaining('复制失败'), findsNothing);
    await t.pump(const Duration(seconds: 4));
    expect(find.text('已复制 1 圈'), findsNothing);
    expect(watch.state.status, StopwatchStatus.running);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('重复点击、重置与卸载时迟到的剪贴板结果不重复或串页', (t) async {
    watch.start();
    now = 1024;
    watch.lap();
    await t.pumpWidget(view());
    wait = Completer<void>();
    await tap(t, '复制圈记录');
    await tap(t, '复制圈记录');
    expect(writes, hasLength(1));
    await tap(t, '重置');
    wait!.complete();
    await t.pump();
    expect(find.textContaining('已复制'), findsNothing);
    await tap(t, '开始');
    now = 2048;
    await tap(t, '计圈');
    wait = Completer<void>();
    await tap(t, '复制圈记录');
    await t.pumpWidget(const SizedBox.shrink());
    wait!.complete();
    await t.pump();
    expect(writes, hasLength(2));
    expect(t.takeException(), isNull);
  });

  testWidgets('Tab 保留原三键次序、Enter 执行复制，隐藏或切换期间不自动写入', (t) async {
    watch.start();
    now = 987;
    watch.lap();
    watch.pause();
    await t.pumpWidget(view());
    for (final label in ['继续', '计圈', '重置', '复制圈记录']) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(Focus.of(t.element(find.text(label))).hasFocus, isTrue,
          reason: label);
    }
    expect(writes, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(writes, ['圈次\t单圈\t累计\r\n1\t00:00:00.987\t00:00:00.987']);
    expect(find.text('已复制 1 圈'), findsOneWidget);
    await t.pumpWidget(view(visible: false));
    watch.start();
    now += 2300;
    watch.lap();
    await t.pump(const Duration(seconds: 3));
    expect(writes, hasLength(1));
    await t.pumpWidget(view());
    expect(find.text('已计 2 圈'), findsOneWidget);
    expect(find.text('已复制 1 圈'), findsNothing);
    expect(find.text('00:00:03.28'), findsOneWidget);
    expect(writes, hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
    expect(t.takeException(), isNull);
  });

  if (_capture.isNotEmpty) {
    testWidgets('可选：用项目字体离屏复核秒表工作区', (t) async {
      expect(RegExp(r'^[a-z0-9-]+$').hasMatch(_capture), isTrue);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.runAsync(() async {
        for (final (family, path) in const [
          (GlassTheme.bodyFontFamily, 'assets/fonts/NotoSansSC-VF.ttf'),
          (GlassTheme.clockFontFamily, 'assets/fonts/CascadiaMono.ttf'),
          (
            'MaterialIcons',
            'build/unit_test_assets/fonts/MaterialIcons-Regular.otf'
          )
        ]) {
          final loader = FontLoader(family)
            ..addFont(
                File(path).readAsBytes().then((b) => ByteData.sublistView(b)));
          await loader.load();
        }
      });
      watch.start();
      for (final delta in [26843, 24267, 27354, 29647, 27859]) {
        now += delta;
        watch.lap();
      }
      watch.pause();
      for (final (width, height, dpr, scale) in const [
        (1120, 650, 1.0, 1.0),
        (760, 406, 1.0, 1.0),
        (806, 406, 1.5, 1.5),
        (381, 460, 2.0, 2.0)
      ]) {
        t.view.physicalSize = Size(width * dpr, height * dpr);
        t.view.devicePixelRatio = dpr;
        final captureKey = GlobalKey();
        await t.pumpWidget(MaterialApp(
            theme: GlassTheme.light,
            home: Builder(
                builder: (context) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: RepaintBoundary(
                        key: captureKey,
                        child: Material(
                            color: const Color(0xffd2e4f2),
                            child: ClockWorkspace(
                                clock: ClockWidget(
                                    smoothSeconds: false,
                                    now: () =>
                                        DateTime(2026, 12, 15, 20, 13, 42)),
                                calendar: const SizedBox.shrink(),
                                stopwatch: StopwatchView(controller: watch),
                                showStopwatch: true)))))));
        await t.pump(const Duration(milliseconds: 400));
        if (width == 806) {
          await tap(t, '复制圈记录');
          await t.pump(const Duration(milliseconds: 300));
        }
        expect(t.takeException(), isNull);
        final boundary =
            t.renderObject<RenderRepaintBoundary>(find.byKey(captureKey));
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: dpr);
          try {
            final bytes =
                await image.toByteData(format: ui.ImageByteFormat.png);
            final output =
                File('build/qa-chrono-home/$_capture-${width}x$height.png');
            await output.parent.create(recursive: true);
            await output.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
          } finally {
            image.dispose();
          }
        });
        await t.pumpWidget(const SizedBox.shrink());
      }
      expect(writes, hasLength(1));
    });
  }
}
