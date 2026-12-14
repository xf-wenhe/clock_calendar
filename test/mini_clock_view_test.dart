import 'dart:ui' show ImageByteFormat, PointerDeviceKind;

import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:clock_calendar_app/widgets/mini_clock_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpMiniClock(
    WidgetTester tester, {
    required VoidCallback onExpand,
    required VoidCallback onClose,
  }) async {
    tester.view.physicalSize = const Size(260, 260);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MiniClockView(
          onExpand: onExpand,
          onClose: onClose,
          use24Hour: true,
          showSeconds: true,
          nativeBackdrop: false,
        ),
      ),
    ));
  }

  testWidgets('迷你窗口独立显示时，时间和日期无下划线，四角透明', (tester) async {
    tester.view.physicalSize = const Size(260, 260);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final boundaryKey = GlobalKey();

    // Match the frameless window: no Scaffold supplies a text style or canvas.
    await tester.pumpWidget(MaterialApp(
      theme: GlassTheme.light,
      home: RepaintBoundary(
        key: boundaryKey,
        child: MiniClockView(
          onExpand: () {},
          onClose: () {},
          use24Hour: true,
          showSeconds: true,
          nativeBackdrop: true,
          now: () => DateTime(2026, 12, 14, 19, 14, 3),
        ),
      ),
    ));

    for (final label in ['19:14:03', '12月14日  周一']) {
      final text = tester.widget<RichText>(find.descendant(
        of: find.text(label),
        matching: find.byType(RichText),
      ));
      expect(text.text.style?.decoration ?? TextDecoration.none,
          TextDecoration.none,
          reason: label);
    }

    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(boundaryKey));
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final pixels = await image.toByteData(format: ImageByteFormat.rawRgba);
        int alpha(int x, int y) =>
            pixels!.getUint8((y * image.width + x) * 4 + 3);
        expect(alpha(130, 130), greaterThan(0));
        for (final x in [0, 259]) {
          for (final y in [0, 259]) {
            expect(alpha(x, y), 0, reason: 'corner ($x, $y)');
          }
        }
      } finally {
        image.dispose();
      }
    });
  });

  testWidgets('260 × 260 显示单处数字时间、日期和圆形表盘', (tester) async {
    await pumpMiniClock(tester, onExpand: () {}, onClose: () {});
    expect(find.byType(MiniClockView), findsOneWidget);
    final labels = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data ?? '')
        .toList();
    expect(
      labels.where((label) => RegExp(r'^\d{2}:\d{2}:\d{2}$').hasMatch(label)),
      hasLength(1),
    );
    expect(
      labels.where(
          (label) => RegExp(r'^\d{1,2}月\d{1,2}日  周[一二三四五六日]$').hasMatch(label)),
      hasLength(1),
    );
    expect(tester.getSize(find.byType(MiniClockView)), const Size(260, 260));
    expect(tester.takeException(), isNull);
  });

  testWidgets('悬停显出按钮，移出隐藏，展开只调用对应回调', (tester) async {
    var expands = 0;
    var closes = 0;
    await pumpMiniClock(
      tester,
      onExpand: () => expands++,
      onClose: () => closes++,
    );

    final expand = find.byTooltip('展开时钟');
    expect(
        tester
            .widget<AnimatedOpacity>(find
                .ancestor(
                  of: expand,
                  matching: find.byType(AnimatedOpacity),
                )
                .first)
            .opacity,
        0);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(
        location: tester.getCenter(find.byType(MiniClockView)));
    await gesture.moveTo(tester.getCenter(find.byType(MiniClockView)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
        tester
            .widget<AnimatedOpacity>(find
                .ancestor(
                  of: expand,
                  matching: find.byType(AnimatedOpacity),
                )
                .first)
            .opacity,
        1);
    await tester.tap(expand);
    expect(expands, 1);
    expect(closes, 0);

    await gesture.moveTo(const Offset(300, 300));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
        tester
            .widget<AnimatedOpacity>(find
                .ancestor(
                  of: expand,
                  matching: find.byType(AnimatedOpacity),
                )
                .first)
            .opacity,
        0);
    await gesture.removePointer();
  });

  testWidgets('Tab 与 Enter 可展开迷你时钟', (tester) async {
    var expands = 0;
    await pumpMiniClock(tester, onExpand: () => expands++, onClose: () {});

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(find.byTooltip('展开时钟'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(expands, 1);
  });

  testWidgets('鼠标按下表盘时立即请求原生窗口拖动', (tester) async {
    const channel = MethodChannel('window_manager');
    final methods = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      if (call.method == 'isFullScreen') return false;
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    await pumpMiniClock(tester, onExpand: () {}, onClose: () {});
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.down(tester.getCenter(find.byType(MiniClockView)));
    await tester.pump();

    expect(methods, ['isFullScreen', 'startDragging']);
    await gesture.up();
  });

  testWidgets('隐藏窗口停止更新时间，恢复立即同步数字和日期', (tester) async {
    tester.view.physicalSize = const Size(260, 260);
    tester.view.devicePixelRatio = 1;
    var now = DateTime(2026, 12, 12, 23, 59, 59);
    DateTime readNow() => now;
    Widget page(bool enabled) => MaterialApp(
          home: Scaffold(
            body: TickerMode(
              enabled: enabled,
              child: MiniClockView(
                onExpand: () {},
                onClose: () {},
                use24Hour: true,
                showSeconds: true,
                nativeBackdrop: false,
                now: readNow,
              ),
            ),
          ),
        );

    await tester.pumpWidget(page(true));
    expect(find.text('23:59:59'), findsOneWidget);
    await tester.pumpWidget(page(false));
    now = DateTime(2026, 12, 13, 0, 0, 5);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('23:59:59'), findsOneWidget);
    expect(find.text('12月12日  周六'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(page(true));
    expect(find.text('00:00:05'), findsOneWidget);
    expect(find.text('12月13日  周日'), findsOneWidget);
    now = DateTime(2026, 12, 13, 0, 0, 6);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:00:06'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
