import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:clock_calendar_app/timing/countdown_controller.dart';
import 'package:clock_calendar_app/widgets/timer_capsule.dart';

void main() {
  testWidgets('胶囊显示倒计时并支持暂停和展开', (tester) async {
    var now = 0;
    var expanded = false;
    final c = CountdownController(now: () => now, autoTick: false);
    addTearDown(c.dispose);
    c.setDuration(60000);
    c.start();
    now = 10000;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 360,
                height: 100,
                child: TimerCapsule(
                    countdown: c, onExpand: () => expanded = true)))));
    expect(find.text('00:50'), findsOneWidget);
    await tester.tap(find.byTooltip('暂停'));
    await tester.pump();
    expect(c.state.status.name, 'paused');
    await tester.tap(find.byTooltip('展开'));
    await tester.pump();
    expect(expanded, true);
  });

  testWidgets('浅色主题下胶囊读数与表面保持足够对比度', (tester) async {
    final c = CountdownController(now: () => 0, autoTick: false);
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: GlassTheme.light,
      home: Scaffold(
        body: SizedBox(
          width: 360,
          height: 100,
          child: TimerCapsule(countdown: c, onExpand: () {}),
        ),
      ),
    ));

    final value = tester.widget<Text>(find.text('25:00'));
    final title = tester.widget<Text>(find.text('倒计时'));
    final surface = tester.widget<Material>(find
        .descendant(
          of: find.byType(TimerCapsule),
          matching: find.byType(Material),
        )
        .first);
    final foregroundLuminance = value.style!.color!.computeLuminance();
    final backgroundLuminance = surface.color!.computeLuminance();
    final contrast = (backgroundLuminance + .05) / (foregroundLuminance + .05);
    expect(contrast, greaterThanOrEqualTo(7));
    final titleLuminance = title.style!.color!.computeLuminance();
    final titleContrast = (backgroundLuminance + .05) / (titleLuminance + .05);
    expect(titleContrast, greaterThanOrEqualTo(4.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('隐藏胶囊停止刷新，恢复时立即显示累计读数', (tester) async {
    var now = 0;
    final c = CountdownController(now: () => now, autoTick: false);
    addTearDown(c.dispose);
    c.setDuration(60000);
    c.start();
    Widget host(bool active) => MaterialApp(
          theme: GlassTheme.light,
          home: Scaffold(
            body: TickerMode(
              enabled: active,
              child: SizedBox(
                width: 360,
                height: 100,
                child: TimerCapsule(countdown: c, onExpand: () {}),
              ),
            ),
          ),
        );

    await tester.pumpWidget(host(true));
    now = 10000;
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('00:50'), findsOneWidget);

    await tester.pumpWidget(host(false));
    now = 20000;
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('00:50'), findsOneWidget);

    // A controller notification must not restart a hidden view's repaint loop.
    c.setPresets([5, 15, 30]);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('00:50'), findsOneWidget);

    await tester.pumpWidget(host(true));
    expect(find.text('00:40'), findsOneWidget);
    c.pause();
    await tester.pump();
    expect(find.byTooltip('继续'), findsOneWidget);
    now = 30000;
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('00:40'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
