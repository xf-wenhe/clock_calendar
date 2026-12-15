import 'dart:async';
import 'package:tray_manager/tray_manager.dart' as tray;

class AppTray with tray.TrayListener {
  AppTray({required this.onAction, void Function()? showMenu})
      : _showMenu = showMenu ??
            (() {
              unawaited(tray.trayManager.popUpContextMenu());
            });
  final void Function(String) onAction;
  final void Function() _showMenu;
  bool _ready = false;
  bool _disposed = false;
  Future<void>? _initializing;
  bool get ready => _ready;

  Future<void> setToolTip(String text) async {
    if (!_ready) return;
    await tray.trayManager.setToolTip(text);
  }

  static tray.Menu buildMenu({required bool alwaysOnTop}) => tray.Menu(items: [
        tray.MenuItem(key: 'clock', label: '时钟日历'),
        tray.MenuItem(key: 'pomodoro', label: '番茄钟'),
        tray.MenuItem(key: 'countdown', label: '倒计时'),
        tray.MenuItem(key: 'stopwatch', label: '秒表'),
        tray.MenuItem(key: 'alarm', label: '闹钟'),
        tray.MenuItem.separator(),
        tray.MenuItem(key: 'mini', label: '迷你模式'),
        tray.MenuItem.checkbox(key: 'top', label: '窗口置顶', checked: alwaysOnTop),
        tray.MenuItem(key: 'settings', label: '设置'),
        tray.MenuItem.separator(),
        tray.MenuItem(key: 'exit', label: '彻底退出'),
      ]);

  Future<void> initialize({required bool alwaysOnTop}) {
    if (_disposed || _ready) return Future<void>.value();
    // One install owns the icon until either registration or rollback ends.
    return _initializing ??=
        Future<void>.microtask(() => _install(alwaysOnTop)).whenComplete(() {
      _initializing = null;
    });
  }

  Future<void> _install(bool alwaysOnTop) async {
    if (_disposed) return;
    // On Windows destroy() assumes that setIcon already initialized its handle.
    await tray.trayManager.setIcon('assets/tray/app_icon.ico');
    try {
      if (_disposed) return;
      await tray.trayManager
          .setContextMenu(buildMenu(alwaysOnTop: alwaysOnTop));
      if (_disposed) return;
      tray.trayManager.addListener(this);
      _ready = true;
    } finally {
      if (!_ready) {
        try {
          await tray.trayManager.destroy();
        } catch (_) {
          // Best effort: don't replace the menu failure with a cleanup failure.
        }
      }
    }
  }

  Future<void> updateMenu({required bool alwaysOnTop}) async {
    if (_ready) {
      await tray.trayManager
          .setContextMenu(buildMenu(alwaysOnTop: alwaysOnTop));
    }
  }

  Future<void> dispose() async {
    // Don't block shutdown on an unfinished channel call. Late installs unwind.
    _disposed = true;
    if (!_ready) return;
    _ready = false;
    tray.trayManager.removeListener(this);
    await tray.trayManager.destroy();
  }

  @override
  void onTrayIconMouseDown() => onAction('toggle');
  @override
  void onTrayIconRightMouseDown() => _showMenu();
  @override
  void onTrayMenuItemClick(tray.MenuItem menuItem) {
    final key = menuItem.key;
    if (key != null) onAction(key);
  }
}
