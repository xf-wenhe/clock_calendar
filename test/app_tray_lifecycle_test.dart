import 'dart:async';

import 'package:clock_calendar_app/services/app_tray.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tray_manager/tray_manager.dart' as tray;

void main() {
  const channel = MethodChannel('tray_manager');
  late AppTray app;
  late List<String> calls;
  late Set<String> failures;
  late Completer<void> gate;
  String? delayed;

  void check(String label, Future<void> Function(WidgetTester) run) {
    testWidgets(label, (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      app = AppTray(onAction: (_) {});
      calls = [];
      failures = {};
      gate = Completer<void>();
      delayed = null;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == delayed) await gate.future;
        if (failures.contains(call.method)) {
          throw PlatformException(code: call.method);
        }
        return true;
      });
      try {
        await run(tester);
      } finally {
        failures.clear();
        if (!gate.isCompleted) gate.complete();
        await app.dispose();
        await tester.pump();
        messenger.setMockMethodCallHandler(channel, null);
        expect(tray.trayManager.hasListeners, isFalse);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  Matcher failsAt(String method) =>
      throwsA(isA<PlatformException>().having((e) => e.code, 'code', method));

  check('提示失败不影响菜单，已完成安装不重复注册', (tester) async {
    failures.add('setToolTip');
    await app.initialize(alwaysOnTop: false);
    expect(app.ready, isTrue);
    expect(tray.trayManager.hasListeners, isTrue);
    await app.initialize(alwaysOnTop: false);
    expect(calls, ['setIcon', 'setContextMenu']);
    await expectLater(app.setToolTip('CHRONO'), failsAt('setToolTip'));
    expect(app.ready, isTrue);
    await app.updateMenu(alwaysOnTop: true);
    expect(
        calls, ['setIcon', 'setContextMenu', 'setToolTip', 'setContextMenu']);
    await app.dispose();
    await app.dispose();
    await app.initialize(alwaysOnTop: false);
    await app.updateMenu(alwaysOnTop: false);
    await app.setToolTip('ignored');
    expect(app.ready, isFalse);
    expect(calls, [
      'setIcon',
      'setContextMenu',
      'setToolTip',
      'setContextMenu',
      'destroy'
    ]);
  });

  check('在途提示不阻塞退出，完成后也不会重新注册', (tester) async {
    delayed = 'setToolTip';
    await app.initialize(alwaysOnTop: false);
    final writing = app.setToolTip('CHRONO');
    await tester.pump();
    await app.dispose();
    expect(calls, ['setIcon', 'setContextMenu', 'setToolTip', 'destroy']);
    gate.complete();
    await writing;
    expect(app.ready, isFalse);
    expect(tray.trayManager.hasListeners, isFalse);
  });

  check('图标自身失败不销毁未创建的资源，允许显式重试', (tester) async {
    failures.add('setIcon');
    await expectLater(app.initialize(alwaysOnTop: true), failsAt('setIcon'));
    expect(calls, ['setIcon']);
    expect(app.ready, isFalse);
    expect(tray.trayManager.hasListeners, isFalse);
    failures.clear();
    await app.initialize(alwaysOnTop: true);
    expect(calls, ['setIcon', 'setIcon', 'setContextMenu']);
    expect(app.ready, isTrue);
  });

  for (final destroyFails in [false, true]) {
    check('菜单失败只清理一次，保留原异常（清理失败：$destroyFails）', (tester) async {
      failures.add('setContextMenu');
      if (destroyFails) failures.add('destroy');
      await expectLater(
          app.initialize(alwaysOnTop: false), failsAt('setContextMenu'));
      expect(app.ready, isFalse);
      expect(tray.trayManager.hasListeners, isFalse);
      await app.dispose();
      await app.dispose();
      expect(calls, ['setIcon', 'setContextMenu', 'destroy']);
    });
  }

  for (final step in ['setIcon', 'setContextMenu']) {
    check('$step 等待期间退出，晚到响应不能重新激活托盘', (tester) async {
      delayed = step;
      final first = app.initialize(alwaysOnTop: false);
      final second = app.initialize(alwaysOnTop: false);
      await tester.pump();
      expect(app.ready, isFalse);
      expect(tray.trayManager.hasListeners, isFalse);
      expect(
          calls, ['setIcon', if (step == 'setContextMenu') 'setContextMenu']);
      final closing = app.dispose();
      await app.initialize(alwaysOnTop: true);
      gate.complete();
      await Future.wait([first, second, closing]);
      expect(app.ready, isFalse);
      expect(tray.trayManager.hasListeners, isFalse);
      expect(calls, [
        'setIcon',
        if (step == 'setContextMenu') 'setContextMenu',
        'destroy'
      ]);
    });
  }

  check('同一轮事件中立即退出，不创建系统托盘', (tester) async {
    final pending = app.initialize(alwaysOnTop: false);
    await app.dispose();
    await pending;
    await app.initialize(alwaysOnTop: true);
    expect(calls, isEmpty);
    expect(app.ready, isFalse);
  });

  check('清理未返回时阻止另一次安装，旧清理不会销毁新图标', (tester) async {
    delayed = 'destroy';
    failures.add('setContextMenu');
    final first = app.initialize(alwaysOnTop: false);
    await tester.pump();
    expect(calls, ['setIcon', 'setContextMenu', 'destroy']);
    final second = app.initialize(alwaysOnTop: true);
    expect(second, same(first));
    failures.clear();
    gate.complete();
    await expectLater(first, failsAt('setContextMenu'));
    await app.initialize(alwaysOnTop: true);
    expect(app.ready, isTrue);
    expect(calls,
        ['setIcon', 'setContextMenu', 'destroy', 'setIcon', 'setContextMenu']);
  });
}
