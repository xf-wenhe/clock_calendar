import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock_calendar_app/agenda/agenda.dart';
import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Optional in-process visual QA, never a screen grab of the desktop.
/// Uses only fixtures and a new temporary directory. Disabled on normal runs.
void main() {
  const capture = bool.fromEnvironment('CHRONO_AGENDA_VISUAL');
  testWidgets('字体与布局：打开日程、查找、调整日期、窄窗', (tester) async {
    final key = GlobalKey();
    final agenda = AgendaController.memory();
    addTearDown(agenda.dispose);
    final anchor = DateTime(2026, 12, 31);
    await agenda.add(DateTime(2027), '预订周末的返程车票');
    await agenda.add(DateTime(2026, 12, 30), '把相册交给奶奶');
    await agenda.add(anchor, '确认温度计电池型号');
    await agenda.toggle(agenda.entries.first.id);
    await agenda.add(anchor, '给客厅的阳台换盆', note: '买好营养土和陶粒，记得留一个小盆。');
    await agenda.add(anchor, '和家人去公园拍合照');
    final dir = capture
        ? await tester.runAsync(() async {
            for (final item in [
              ('Noto Sans SC', 'assets/fonts/NotoSansSC-VF.ttf'),
              ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
            ]) {
              final loader = FontLoader(item.$1)
                ..addFont(rootBundle.load(item.$2));
              await loader.load();
            }
            return Directory.systemTemp.createTemp('chrono_agenda_visual_');
          })
        : null;
    Future<void> snap(String name) async {
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final rect =
          tester.getRect(find.byKey(const Key('chrono-agenda-dialog')));
      expect(rect.left, greaterThanOrEqualTo(0));
      if (dir == null) return;
      final layer = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
      await tester.runAsync(() async {
        final image = await layer.toImage(pixelRatio: 1.5);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File('${dir.path}/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(568, 602);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: GlassTheme.light.copyWith(platform: TargetPlatform.windows),
        scrollBehavior:
            const MaterialScrollBehavior().copyWith(scrollbars: false),
        home: Scaffold(
          backgroundColor: const Color(0xffb5d2dc),
          body: Center(
              child: Builder(
                  builder: (context) => TextButton(
                        onPressed: () => showAgendaDialog(context,
                            controller: agenda,
                            initialDate: anchor,
                            now: () => anchor),
                        child: const Text('打开'),
                      ))),
        ),
      ),
    ));
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer();
    Future<void> click(Finder finder) async {
      final point = tester.getCenter(finder);
      await mouse.moveTo(point);
      await mouse.down(point);
      await mouse.up();
      await mouse.moveTo(Offset.zero);
    }

    await click(find.text('打开'));
    await snap('day');
    await click(find.byTooltip('后一天'));
    await tester.pumpAndSettle();
    await click(find.byTooltip('后一天'));
    await snap('empty');
    await click(find.text('今天'));
    await tester.pumpAndSettle();
    await click(find.text('全部待办'));
    await snap('all');
    await click(find.byTooltip('编辑日程').first);
    await snap('edit');
    await click(find.byTooltip('返回日程'));
    await tester.pumpAndSettle();
    await click(find.byTooltip('返回日程'));
    await tester.pumpAndSettle();
    await click(find.text('今天'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(395, 400);
    await snap('compact');
    await mouse.removePointer();
    if (dir != null) debugPrint('AGENDA_VISUAL=${dir.path}');
  });
}
