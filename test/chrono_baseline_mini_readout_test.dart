import 'dart:ui' show PointerDeviceKind;

import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:clock_calendar_app/widgets/clock_widget.dart';
import 'package:clock_calendar_app/widgets/mini_clock_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

  for (final scale in [1.0, 1.25, 1.5, 2.0]) {
    testWidgets('迷你时钟 / $scale 倍像素与文字 / 12、24 小时读数不换行，表盘与悬停按钮可用', (t) async {
      t.view.devicePixelRatio = scale;
      t.view.physicalSize = const Size(260, 260) * scale;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      var expanded = 0, exited = 0;
      for (final use24 in [false, true]) {
        for (final seconds in [true, false]) {
          await t.pumpWidget(MaterialApp(
            theme: GlassTheme.light,
            home: MiniClockView(
              now: () => DateTime(2026, 12, 31, 23, 59, 59),
              onExpand: () => expanded++,
              onClose: () => exited++,
              use24Hour: use24,
              showSeconds: seconds,
              nativeBackdrop: false,
            ),
          ));
          await t.pump();
          final display =
              (use24 ? '23:59' : '下午 11:59') + (seconds ? ':59' : '');
          final readout = find.text(display);
          expect(readout, findsOneWidget);
          final clock = t.getRect(find.byType(ClockWidget));
          expect(clock.height, greaterThanOrEqualTo(100), reason: display);
          final paragraph = t.renderObject<RenderParagraph>(readout);
          final start = paragraph.localToGlobal(Offset.zero);
          final end =
              paragraph.localToGlobal(paragraph.size.bottomRight(Offset.zero));
          expect(start.dx, greaterThanOrEqualTo(10));
          expect(end.dx, lessThanOrEqualTo(250));
          expect(end.dy - start.dy, inInclusiveRange(16, 62));
          expect(start.dy, greaterThan(clock.bottom));
          expect(
              paragraph.getBoxesForSelection(TextSelection(
                  baseOffset: display.length - 1,
                  extentOffset: display.length)),
              isNotEmpty);
          // Chinese and Latin glyphs may be separate text runs, but their
          // visual boxes should still occupy one common line.
          final boxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: display.length));
          expect(boxes, isNotEmpty);
          expect(
              boxes.every((b) =>
                  b.top < boxes.first.bottom && b.bottom > boxes.first.top),
              isTrue);
          if (!use24) {
            expect(t.widget<Text>(readout).style?.fontFamilyFallback,
                contains(GlassTheme.bodyFontFamily));
          }
          expect(t.takeException(), isNull);
        }
      }
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(115, 120));
      await mouse.moveTo(const Offset(133, 18));
      await t.pump();
      await t.pump(const Duration(milliseconds: 240));
      await t.tap(find.byTooltip('展开时钟'));
      await t.pump();
      await t.tap(find.byTooltip('关闭迷你时钟'));
      await t.pump();
      expect(expanded, 1);
      expect(exited, 1);
      await mouse.removePointer();
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
