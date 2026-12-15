import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks, visibleForTesting;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MethodChannel, rootBundle;
import 'package:window_manager/window_manager.dart';
import 'package:screen_retriever/screen_retriever.dart';

import 'widgets/clock_widget.dart';
import 'widgets/calendar_widget.dart';
import 'widgets/stopwatch_view.dart';
import 'timing/stopwatch_controller.dart';
import 'timing/stopwatch_core.dart';
import 'timing/countdown_controller.dart';
import 'services/countdown_store.dart';
import 'widgets/countdown_view.dart';
import 'timing/alarm_controller.dart';
import 'widgets/alarm_view.dart';
import 'widgets/alarm_reminder.dart';
import 'pomodoro/pomodoro_controller.dart';
import 'pomodoro/task_hive.dart';
import 'widgets/pomodoro_view.dart';
import 'widgets/timer_capsule.dart';
import 'timing/countdown_core.dart';
import 'services/app_tray.dart';
import 'services/window_bounds.dart';
import 'services/window_preferences.dart';
import 'services/tray_timer_status.dart';
import 'services/display_topology.dart';
import 'services/sound_controller.dart';
import 'services/reminder_queue.dart';
import 'services/window_glass.dart';
import 'theme/glass_theme.dart';
import 'widgets/clock_workspace.dart';
import 'widgets/mini_clock_view.dart';
import 'agenda/agenda.dart';
import 'widgets/chrono_commands.dart';
import 'widgets/chrono_activity_indicator.dart';
import 'world_time/world_time.dart';
import 'date_tools/date_tools.dart';
import 'holiday_tools/holiday_tools.dart';

bool _earlyNativeBackdropConfigured = false;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    const sources = {
      'lunar-flutter': 'third_party/lunar/LICENSE',
      'holiday-cn': 'third_party/holiday-cn/LICENSE',
      'tempo-app': 'third_party/tempo/LICENSE',
      'pomodoro-focus': 'third_party/pomodoro-focus/LICENSE',
      'turboc/pomodoro': 'third_party/turboc-pomodoro/LICENSE',
      'Hive': 'third_party/hive/LICENSE',
      'tray_manager': 'third_party/tray-manager/LICENSE',
      'menu_base': 'third_party/menu-base/LICENSE',
      'shortid': 'third_party/shortid/LICENSE',
      'screen_retriever': 'third_party/screen-retriever/LICENSE',
      'audioplayers': 'third_party/audioplayers/LICENSE',
    };
    for (final entry in sources.entries) {
      yield LicenseEntryWithLineBreaks(
          [entry.key], await rootBundle.loadString(entry.value));
    }
  });
  await windowManager.ensureInitialized();
  const useNativeBackdrop = bool.fromEnvironment(
      'CLOCK_CALENDAR_NATIVE_BACKDROP',
      defaultValue: true);
  const useLegacyAcrylic =
      bool.fromEnvironment('CLOCK_CALENDAR_LEGACY_ACRYLIC');
  if (Platform.isWindows && (useNativeBackdrop || useLegacyAcrylic)) {
    try {
      await windowManager.setBackgroundColor(Colors.transparent);
      _earlyNativeBackdropConfigured = await WindowGlass().apply(
        enabled: true,
        legacyAccentAcrylic: useLegacyAcrylic,
      );
    } catch (_) {
      _earlyNativeBackdropConfigured = false;
    }
  }
  runApp(const ClockCalendarApp());
}

class ClockCalendarApp extends StatelessWidget {
  const ClockCalendarApp({
    super.key,
    @visibleForTesting this.dataDirectory,
    @visibleForTesting this.initialWindowPreferences,
    @visibleForTesting this.soundBackend,
  });

  @visibleForTesting
  final Directory? dataDirectory;
  @visibleForTesting
  final WindowPreferences? initialWindowPreferences;
  @visibleForTesting
  final SoundBackend? soundBackend;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chrono · 时钟与日历',
      debugShowCheckedModeBanner: false,
      theme: GlassTheme.light,
      // 桌面端默认会给可滚动视图画滚动条；本应用内容都按可用空间自适应铺满，
      // 不需要滚动条，统一关掉更干净。
      scrollBehavior:
          const MaterialScrollBehavior().copyWith(scrollbars: false),
      home: _AppShell(
        dataDirectory: dataDirectory,
        initialWindowPreferences: initialWindowPreferences,
        soundBackend: soundBackend,
      ),
    );
  }
}

/// 顶层外壳：负责「完整界面」与「迷你挂件」两种形态，并监听窗口尺寸自动切换。
class _AppShell extends StatefulWidget {
  const _AppShell(
      {this.dataDirectory, this.initialWindowPreferences, this.soundBackend});

  final Directory? dataDirectory;
  final WindowPreferences? initialWindowPreferences;
  final SoundBackend? soundBackend;

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell>
    with WindowListener, SingleTickerProviderStateMixin
    implements ScreenListener {
  bool _isMini = false;
  bool _isCapsule = false;
  bool _capsulePomodoro = false;
  bool _capsuleStopwatch = false;
  bool _autoCapsule = false;
  bool _holidayAutoUpdate = true;
  bool _lastCountdownRunning = false;
  bool _lastPomodoroRunning = false;
  bool _showStopwatch = false;
  bool _showCountdown = false;
  bool _showAlarm = false;
  bool _showPomodoro = false;
  bool _nativeBackdropConfigured = false;
  bool _pomodoroChanged = false;
  bool _closeToTray = false;
  bool _alwaysOnTop = false;
  bool _use24Hour = true;
  bool _showSeconds = true;
  bool _smoothSeconds = true;
  String? _worldTimeCityKey;
  Map<String, dynamic> _windowStoredFields = const {};
  bool _trayReady = false;
  bool _windowVisible = true;
  bool _restoringWindow = true;
  bool _closeWaitingForWindow = false;
  late final Future<void> _windowInitialization;
  bool _switchingWindow = false;
  bool _expandAfterMiniTransition = false;
  int _windowGeometryVersion = 0;
  Rect? _fullBounds;
  Timer? _windowSaveTimer;
  Timer? _displayPollTimer;
  bool _pollingDisplays = false;
  final DisplayTopologyTracker _displayTopology = DisplayTopologyTracker();
  late final AppTray _tray;
  late final TrayTimerStatus _trayTimers;
  final WindowGlass _windowGlass = WindowGlass();
  late final CountdownStore _windowStore;
  late final SoundController _sound;
  late final Future<void> _soundInitialization;
  late final CountdownStore _soundStore;
  bool _soundChanged = false;
  bool _applyingSavedSound = false;
  final Set<String> _recoveredRecords = {};
  bool _alarmChanged = false;
  final _reminders = ReminderQueue();
  final _visibleReminder = ValueNotifier<ReminderTicket?>(null);
  DialogRoute<void>? _reminderRoute;
  ReminderTicket? _soundingReminder;
  Future<void> _reminderAudio = Future.value();
  bool _openingReminder = false;
  Timer? _reminderRevealRetry;
  int _reminderExpandAttempts = 0;
  bool _revealingReminder = false;
  bool _reminderAboveAnotherDialog = false;
  bool _countdownChanged = false;
  final StopwatchController _stopwatch = StopwatchController();
  final CalendarController _calendarController = CalendarController();
  late final AgendaController _agenda;
  late final Directory _holidayCache;
  bool _featuresReady = false;
  bool _commandsOpen = false;
  bool _closingWindow = false;
  bool _hidingWindow = false;
  static const _instanceChannel = MethodChannel('clock_calendar_app/instance');
  late final CountdownController _countdown;
  late final CountdownStore _countdownStore;
  late final AlarmController _alarms;
  late final CountdownStore _alarmStore;
  late final PomodoroController _pomodoro;
  late final CountdownStore _pomodoroStore;
  late final TaskHiveStore _taskHive;
  String? _taskMigrationNotice;
  static const double _miniSize = 260;
  static const double _enterMiniWidth = 380;
  static const double _exitMiniWidth = 470;
  // Initialize DWM before the first Flutter frame. Unsupported systems keep
  // the readable opaque surfaces when the native channel rejects the backdrop.
  static const bool _useNativeBackdrop = bool.fromEnvironment(
      'CLOCK_CALENDAR_NATIVE_BACKDROP',
      defaultValue: true);
  static const bool _useLegacyAccentAcrylic =
      bool.fromEnvironment('CLOCK_CALENDAR_LEGACY_ACRYLIC');

  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();
  late final Animation<double> _fade =
      CurvedAnimation(parent: _enter, curve: Curves.easeOut);
  late final Animation<double> _scale = Tween<double>(begin: 0.96, end: 1.0)
      .animate(CurvedAnimation(parent: _enter, curve: Curves.easeOutCubic));

  @override
  void initState() {
    super.initState();
    _nativeBackdropConfigured = _earlyNativeBackdropConfigured;
    final base = widget.dataDirectory?.path ??
        Platform.environment['LOCALAPPDATA'] ??
        Directory.systemTemp.path;
    _holidayCache = Directory('$base/clock_calendar_app/holidays');
    _agenda = AgendaController(File('$base/clock_calendar_app/agenda_v1.json'));
    unawaited(_agenda.load());
    _windowStore = CountdownStore(File('$base/clock_calendar_app/window.json'));
    _soundStore = CountdownStore(File('$base/clock_calendar_app/sound.json'));
    _sound = SoundController(backend: widget.soundBackend);
    _sound.addListener(_saveSound);
    _soundInitialization = _restoreSound();
    _tray = AppTray(onAction: _handleTrayAction);
    _windowGlass.setChangedListener(_onWindowGlassChanged);
    screenRetriever.addListener(this);
    _displayPollTimer =
        Timer.periodic(const Duration(seconds: 10), (_) => _pollDisplays());
    _countdownStore =
        CountdownStore(File('$base/clock_calendar_app/countdown.json'));
    _alarmStore = CountdownStore(File('$base/clock_calendar_app/alarms.json'));
    _pomodoroStore =
        CountdownStore(File('$base/clock_calendar_app/pomodoro.json'));
    _taskHive = TaskHiveStore('$base/clock_calendar_app');
    _pomodoro = PomodoroController(
        onChanged: (snapshot) {
          _pomodoroChanged = true;
          if (_closingWindow) return;
          _pomodoroStore.save(snapshot);
        },
        // Timer ticks update only the restart snapshot; Hive receives edits.
        onTasksChanged: (tasks) {
          if (!_closingWindow) _taskHive.saveTasks(tasks);
        },
        onCompleted: () => _queueReminder(ReminderKind.pomodoro));
    _alarms = AlarmController(
        onChanged: (snapshot) {
          _alarmChanged = true;
          if (_closingWindow) return;
          _alarmStore.save(snapshot);
        },
        onRing: () => _queueReminder(ReminderKind.alarm));
    _countdown = CountdownController(
        onChanged: (snapshot) {
          _countdownChanged = true;
          if (_closingWindow) return;
          _countdownStore.save(snapshot);
        },
        onComplete: () => _queueReminder(ReminderKind.countdown));
    _trayTimers =
        TrayTimerStatus(read: _readTrayTimers, write: _tray.setToolTip);
    _countdown.addListener(_refreshTrayTimers);
    _pomodoro.addListener(_refreshTrayTimers);
    _stopwatch.addListener(_refreshTrayTimers);
    unawaited(_restoreFeatures());
    _countdown.addListener(_countdownActivityChanged);
    _pomodoro.addListener(_pomodoroActivityChanged);
    windowManager.addListener(this);
    _instanceChannel.setMethodCallHandler((call) async {
      if (call.method == 'restore' && call.arguments == null) {
        await _restoreFromUserActivation();
      }
    });
    _windowInitialization = _initializeDesktop();
    unawaited(_windowInitialization.then((_) => _kickReminders()));
  }

  TrayTimerSnapshot _readTrayTimers() {
    final focus = _pomodoro.state;
    return TrayTimerSnapshot(
      countdown: _countdown.state.status,
      countdownMs: _countdown.remainingMs,
      focusRunning: focus.isRunning,
      focusPaused: focus.isPaused,
      phase: focus.phase,
      focusMs: focus.remainingDuration.inMilliseconds,
      stopwatch: _stopwatch.state.status,
      elapsedMs: _stopwatch.elapsedMs,
    );
  }

  void _refreshTrayTimers() => _trayTimers.refresh();

  void _countdownActivityChanged() {
    final running = _countdown.state.status == CountdownStatus.running;
    if (running &&
        !_lastCountdownRunning &&
        _autoCapsule &&
        _windowVisible &&
        !_isMini &&
        !_restoringWindow) {
      unawaited(_enterMini(capsule: true));
    }
    _lastCountdownRunning = running;
  }

  void _pomodoroActivityChanged() {
    final running = _pomodoro.state.isRunning;
    if (running &&
        !_lastPomodoroRunning &&
        _autoCapsule &&
        _windowVisible &&
        !_isMini &&
        !_restoringWindow) {
      unawaited(_enterMini(capsule: true, preferPomodoro: true));
    }
    _lastPomodoroRunning = running;
  }

  void _saveSound() {
    if (_applyingSavedSound || _closingWindow) return;
    _soundChanged = true;
    _soundStore.save(_sound.snapshot());
  }

  void _noteRecovery(String label, CountdownStore store) {
    if (mounted && !_closingWindow && store.usedBackup) {
      _recoveredRecords.add(label);
    }
  }

  Future<void> _restoreSound() async {
    final saved = await _soundStore.load();
    if (mounted && !_closingWindow && !_soundChanged && saved != null) {
      _noteRecovery('声音设置', _soundStore);
      _applyingSavedSound = true;
      try {
        _sound.restore(saved);
      } finally {
        _applyingSavedSound = false;
      }
    }
  }

  Future<void> _initializeDesktop() async {
    // Both ordinary exit and close-to-tray must reach onWindowClose. Without
    // this WM_CLOSE can destroy the runner before its Dart stores have flushed.
    try {
      await windowManager.setPreventClose(true);
    } catch (_) {
      // Unsupported desktop host: the underlying native close still works.
    }
    if (!mounted) return;
    final saved =
        widget.initialWindowPreferences?.toMap() ?? await _windowStore.load();
    if (!mounted) return;
    _windowStoredFields = saved ?? const {};
    final prefs = WindowPreferences.fromMap(_windowStoredFields);
    _noteRecovery('窗口设置', _windowStore);
    _windowGeometryVersion++;
    _restoringWindow = true;
    _closeToTray = prefs.closeToTray;
    _alwaysOnTop = prefs.alwaysOnTop;
    _use24Hour = prefs.use24Hour;
    _showSeconds = prefs.showSeconds;
    _smoothSeconds = prefs.smoothSeconds;
    _worldTimeCityKey = prefs.worldTimeCityKey;
    _autoCapsule = prefs.autoCapsule;
    _holidayAutoUpdate = prefs.holidayAutoUpdate;
    _isCapsule = prefs.mini && prefs.capsule;
    _capsuleStopwatch = _isCapsule && prefs.capsuleStopwatch;
    _capsulePomodoro =
        _isCapsule && !_capsuleStopwatch && prefs.capsulePomodoro;
    if (_isCapsule) {
      _showStopwatch = _capsuleStopwatch;
      _showPomodoro = _capsulePomodoro;
      _showCountdown = !_capsuleStopwatch && !_capsulePomodoro;
      _showAlarm = false;
    }
    _fullBounds = prefs.fullBounds == null ||
            isRestorableFullWindowBounds(
              prefs.fullBounds!,
              miniThreshold: _enterMiniWidth,
            )
        ? prefs.fullBounds
        : null;
    try {
      await _tray.initialize(alwaysOnTop: _alwaysOnTop);
      if (!mounted) {
        await _tray.dispose();
        return;
      }
      _trayReady = _tray.ready;
      if (_trayReady && !_closingWindow) _trayTimers.setReady(true);
    } catch (_) {
      // Tray availability is independent from graceful native exit.
      _trayReady = false;
    }
    try {
      if (!mounted || _closingWindow) return;
      await windowManager.setAlwaysOnTop(_alwaysOnTop || prefs.mini);
      if (prefs.mini) {
        await windowManager.setAsFrameless();
        await windowManager.setHasShadow(false);
        await _windowGlass.setMiniMode(true);
        await windowManager.setSize(
          prefs.capsule
              ? const Size(360, 100)
              : const Size(_miniSize, _miniSize),
        );
        if (mounted) setState(() => _isMini = true);
      }
      if (prefs.bounds != null) {
        if (canRestoreSavedWindowBounds(
          prefs.bounds!,
          miniMode: prefs.mini,
          miniThreshold: _enterMiniWidth,
        )) {
          await _setVisibleBounds(prefs.bounds!);
        } else {
          await windowManager.setSize(const Size(1120, 760));
          await windowManager.setAlignment(Alignment.center);
        }
      }
    } catch (_) {
      // Native chrome fallbacks do not turn off the registered close handler.
    } finally {
      _restoringWindow = false;
      if (mounted) {
        setState(() {});
        await _configureWindowBackdrop();
        unawaited(_pollDisplays());
      }
    }
  }

  void _onWindowGlassChanged(bool configured) {
    if (!mounted) return;
    if (_nativeBackdropConfigured != configured) {
      setState(() => _nativeBackdropConfigured = configured);
    }
    if (!configured) {
      unawaited(_setTransparentWindowForFlutterFallback());
    }
  }

  Future<void> _setTransparentWindowForFlutterFallback() async {
    // A native 'changed: false' callback can arrive after the mini-mode reset.
    // window_manager's transparent accent would put the rectangle back.
    if (_isMini) return;
    try {
      await windowManager.setBackgroundColor(Colors.transparent);
    } catch (_) {}
  }

  Future<void> _configureWindowBackdrop() async {
    if (_isMini || (!_useNativeBackdrop && !_useLegacyAccentAcrylic)) {
      if (_isMini) {
        // Windows 11 composites its backdrop outside the 12 dp HWND region.
        // Clear both system and accent backdrops; Flutter paints the mini
        // gradient. Expanding restores Acrylic on the regular window.
        await _windowGlass.apply(enabled: false);
      } else {
        await _setTransparentWindowForFlutterFallback();
      }
      if (mounted && _nativeBackdropConfigured) {
        setState(() => _nativeBackdropConfigured = false);
      }
      return;
    }
    var configured = false;
    try {
      await windowManager.setBackgroundColor(Colors.transparent);
      configured = await _windowGlass.apply(
        enabled: true,
        legacyAccentAcrylic: _useLegacyAccentAcrylic,
      );
    } catch (_) {
      configured = false;
    }

    if (!configured) {
      await _windowGlass.apply(enabled: false);
      await _setTransparentWindowForFlutterFallback();
    }

    if (mounted) {
      // Force a fresh Flutter frame after native resize/composition changes.
      setState(() => _nativeBackdropConfigured = configured);
    }
  }

  Future<void> _setVisibleBounds(Rect bounds) async {
    try {
      final displays = await screenRetriever.getAllDisplays();
      final areas = [
        for (final d in displays)
          if (d.visiblePosition != null && d.visibleSize != null)
            d.visiblePosition! & d.visibleSize!
      ];
      await windowManager.setBounds(keepWindowVisible(bounds, areas));
    } catch (_) {
      // The display plugin can temporarily lose its work-area sample. Size
      // restore is independent from locating the centre of that work area.
      try {
        await windowManager.setSize(bounds.size);
      } catch (_) {}
      try {
        await windowManager.setAlignment(Alignment.center);
      } catch (_) {}
    }
  }

  Future<void> _pollDisplays() async {
    if (!mounted || _pollingDisplays || _restoringWindow || _switchingWindow) {
      return;
    }
    _pollingDisplays = true;
    try {
      final displays = await screenRetriever.getAllDisplays();
      final changed = _displayTopology.update([
        for (final display in displays)
          '${display.id}:${display.visiblePosition}:${display.visibleSize}:${display.size}:${display.scaleFactor}',
      ]);
      if (changed && mounted) {
        await _setVisibleBounds(await windowManager.getBounds());
      }
    } catch (_) {
      // A failed sample is ignored; the next poll retries.
    } finally {
      _pollingDisplays = false;
    }
  }

  void _scheduleWindowSave() {
    if (_restoringWindow || _switchingWindow || _closingWindow) return;
    _windowSaveTimer?.cancel();
    _windowSaveTimer = Timer(const Duration(milliseconds: 500), _saveWindow);
  }

  Future<void> _saveWindow() async {
    if (_restoringWindow || _switchingWindow) return;
    final geometryVersion = _windowGeometryVersion;
    try {
      final bounds = await windowManager.getBounds();
      // A mode switch can finish while getBounds is in flight. Discard that
      // sample instead of pairing old geometry with the new window mode.
      if (!mounted ||
          _restoringWindow ||
          _switchingWindow ||
          geometryVersion != _windowGeometryVersion) {
        return;
      }
      if (!_isMini) {
        _fullBounds = updateFullWindowBounds(
          _fullBounds,
          bounds,
          miniThreshold: _enterMiniWidth,
        );
      }
      final savedBounds = !_isMini &&
              !isRestorableFullWindowBounds(
                bounds,
                miniThreshold: _enterMiniWidth,
              )
          ? _fullBounds ?? Rect.fromLTWH(bounds.left, bounds.top, 1120, 760)
          : bounds;
      _windowStore.save({
        ..._windowStoredFields,
        ...WindowPreferences(
          closeToTray: _closeToTray,
          alwaysOnTop: _alwaysOnTop,
          use24Hour: _use24Hour,
          showSeconds: _showSeconds,
          smoothSeconds: _smoothSeconds,
          worldTimeCityKey: _worldTimeCityKey,
          capsule: _isCapsule,
          capsulePomodoro: _isCapsule && _capsulePomodoro,
          capsuleStopwatch: _isCapsule && _capsuleStopwatch,
          autoCapsule: _autoCapsule,
          holidayAutoUpdate: _holidayAutoUpdate,
          mini: _isMini,
          bounds: savedBounds,
          fullBounds: _fullBounds,
        ).toMap(),
      });
    } catch (_) {}
  }

  @override
  void onWindowMoved() => _scheduleWindowSave();

  @override
  void onWindowResized() => _scheduleWindowSave();

  @override
  void onScreenEvent(String eventName) async {
    if (_restoringWindow || _switchingWindow) return;
    try {
      await _setVisibleBounds(await windowManager.getBounds());
    } catch (_) {}
  }

  @override
  void onWindowClose() async {
    if (_closingWindow || _hidingWindow || _closeWaitingForWindow) return;
    if (_restoringWindow) {
      _closeWaitingForWindow = true;
      try {
        await _windowInitialization.timeout(const Duration(seconds: 2));
      } catch (_) {
        // Even on a wedged startup, never save default geometry/preferences
        // over the not-yet-read profile. _saveWindow checks _restoringWindow.
      } finally {
        _closeWaitingForWindow = false;
      }
    }
    if (!mounted || _closingWindow || _hidingWindow || _tryCloseReminder()) {
      return;
    }
    if (!_closeToTray || !_trayReady) {
      await _quitWorkspace();
      return;
    }
    _hidingWindow = true;
    try {
      await _saveWindow();
      await windowManager.hide();
      if (mounted) setState(() => _windowVisible = false);
    } catch (_) {
      // Do not mark the workspace hidden if the native hide call failed.
    } finally {
      _hidingWindow = false;
      _kickReminders();
    }
  }

  Future<void> _quitWorkspace() async {
    if (!mounted || _closingWindow || _tryCloseReminder()) return;
    // Let the active dialog handle dismissal first (a dirty agenda may ask
    // for confirmation). Native title-bar X must not bypass it.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      await Navigator.of(context).maybePop();
      return;
    }
    setState(() => _closingWindow = true);
    _trayTimers.setReady(false);
    _windowSaveTimer?.cancel();
    try {
      await _saveWindow();
      // Restore has no pending edits: timer inputs stay disabled until load
      // completes, and late loaders discard their work if the user exits.
      // Flush actual ongoing edits without waiting for unrelated startup reads.
      await _flushAllStores().timeout(const Duration(seconds: 5));
      await _taskHive.close().timeout(const Duration(seconds: 5));
      try {
        await _sound.stop().timeout(const Duration(seconds: 1));
        await _tray.dispose().timeout(const Duration(seconds: 1));
      } catch (_) {
        // An unavailable tray or audio backend must not trap the process.
      }
      try {
        await windowManager.setPreventClose(false);
      } catch (_) {}
      await windowManager.destroy();
    } catch (error) {
      if (mounted) {
        if (!_windowVisible) {
          setState(() => _windowVisible = true);
          try {
            if (await windowManager.isMinimized()) {
              await windowManager.restore();
            }
            await windowManager.show();
          } catch (_) {}
        }
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('没有正常退出'),
            content: Text(error is _QuitWriteFailure
                ? '尚未保存：${error.labels.join('、')}。窗口会保留，请稍后再退出以重试。'
                : '保存或关闭尚未完成。窗口会保留，你可以稍后重试。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('返回'),
              ),
            ],
          ),
        );
      }
      if (mounted) {
        setState(() {
          _closingWindow = false;
          _trayReady = _tray.ready;
        });
        if (_trayReady) _trayTimers.setReady(true);
        _kickReminders();
      }
    }
  }

  /// 提醒前确保窗口可见：若隐藏到托盘/最小化则恢复显示，但刻意不调用 focus，
  /// 避免提醒无故抢夺用户当前键盘焦点。
  Future<void> _revealWindowForAlert() async {
    if (_isMini) {
      try {
        await _exitMini();
      } catch (_) {
        return;
      }
    }
    if (!mounted || _closingWindow || _hidingWindow) return;
    try {
      if (!_windowVisible || !await windowManager.isVisible()) {
        if (!mounted || _closingWindow || _hidingWindow) return;
        setState(() => _windowVisible = true);
        if (await windowManager.isMinimized()) await windowManager.restore();
        await windowManager.show();
        // 不显式调用 focus()，不把用户从其他应用切走。
      }
    } catch (_) {
      // In-app reminders still work when the host cannot report visibility.
    }
  }

  Future<void> _flushAllStores() async {
    if (_pomodoroChanged) _pomodoroStore.save(_pomodoro.snapshot());
    if (_countdownChanged) _countdownStore.save(_countdown.snapshot());
    if (_alarmChanged) _alarmStore.save(_alarms.snapshot());
    final stores = <(String, CountdownStore)>[
      ('窗口设置', _windowStore),
      ('声音设置', _soundStore),
      ('专注', _pomodoroStore),
      ('倒计时', _countdownStore),
      ('闹钟', _alarmStore),
    ];
    await Future.wait([
      for (final (_, store) in stores) store.flush(),
      _taskHive.flush(),
      _agenda.flush(),
    ]);
    await Future.wait([
      for (final (_, store) in stores)
        if (store.lastWritePersisted == false) store.retryLastFailedWrite(),
    ]);
    final failed = [
      for (final (label, store) in stores)
        if (store.lastWritePersisted == false) label,
    ];
    if (failed.isNotEmpty) throw _QuitWriteFailure(failed);
  }

  @override
  void onWindowMinimize() {
    if (mounted) setState(() => _windowVisible = false);
  }

  @override
  void onWindowRestore() {
    if (mounted) {
      setState(() => _windowVisible = true);
      _kickReminders();
    }
  }

  Future<void> _setTop(bool value) async {
    setState(() => _alwaysOnTop = value);
    try {
      await windowManager.setAlwaysOnTop(value || _isMini);
      await _tray.updateMenu(alwaysOnTop: value);
    } catch (_) {}
    await _saveWindow();
  }

  Future<void> _setCloseToTray(bool value) async {
    if (value && !_trayReady) return;
    setState(() => _closeToTray = value);
    await _saveWindow();
  }

  Future<void> _showWindowSettings() async {
    if (!mounted) return;
    await showDialog<void>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                  backgroundColor: const Color(0xF5EAF4FF),
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: const BorderSide(color: GlassPalette.edgeSoft),
                  ),
                  titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
                  contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  actionsPadding: const EdgeInsets.fromLTRB(16, 0, 18, 12),
                  title: const Text('设置'),
                  content: SizedBox(
                      width: 400,
                      child: SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                            '开启后，关闭窗口会转入托盘。计时与闹钟仍会继续运行。',
                            style: TextStyle(
                              color: GlassPalette.ink,
                              fontSize: 13,
                              height: 1.5,
                            ),
                          ),
                        ),
                        if (_recoveredRecords.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              '本次读取了上一次可用的本地备份：${_recoveredRecords.join('、')}。请核对最近的改动。',
                              style: const TextStyle(
                                  color: GlassPalette.mutedInk, fontSize: 13),
                            ),
                          ),
                        SwitchListTile(
                            title: const Text('关闭到托盘',
                                style: TextStyle(
                                    color: GlassPalette.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                            subtitle: _trayReady
                                ? null
                                : const Text('托盘不可用',
                                    style: TextStyle(
                                        color: GlassPalette.mutedInk,
                                        fontSize: 12)),
                            value: _closeToTray,
                            onChanged: _trayReady
                                ? (v) {
                                    _setCloseToTray(v);
                                    refresh(() {});
                                  }
                                : null),
                        SwitchListTile(
                            title: const Text('窗口置顶',
                                style: TextStyle(
                                    color: GlassPalette.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                            value: _alwaysOnTop,
                            onChanged: (v) {
                              _setTop(v);
                              refresh(() {});
                            }),
                        SwitchListTile(
                            title: const Text('24 小时制',
                                style: TextStyle(
                                    color: GlassPalette.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                            value: _use24Hour,
                            onChanged: (v) {
                              setState(() => _use24Hour = v);
                              _saveWindow();
                              refresh(() {});
                            }),
                        SwitchListTile(
                            title: const Text('显示秒',
                                style: TextStyle(
                                    color: GlassPalette.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                            value: _showSeconds,
                            onChanged: (v) {
                              setState(() => _showSeconds = v);
                              _saveWindow();
                              refresh(() {});
                            }),
                        SwitchListTile(
                          title: const Text('平滑秒针'),
                          subtitle: const Text('关闭后逐秒走动，减少重绘'),
                          value: _smoothSeconds,
                          onChanged: !_showSeconds
                              ? null
                              : (value) {
                                  setState(() => _smoothSeconds = value);
                                  unawaited(_saveWindow());
                                  refresh(() {});
                                },
                        ),
                        SwitchListTile(
                            title: const Text('开始计时后自动缩为胶囊',
                                style: TextStyle(
                                    color: GlassPalette.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                            value: _autoCapsule,
                            onChanged: (v) {
                              setState(() => _autoCapsule = v);
                              _saveWindow();
                              refresh(() {});
                            }),
                        SwitchListTile(
                            title: const Text('自动检查调休数据更新',
                                style: TextStyle(
                                    color: GlassPalette.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                            subtitle: const Text('每 7 天最多检查一次',
                                style: TextStyle(
                                    color: GlassPalette.mutedInk,
                                    fontSize: 12)),
                            value: _holidayAutoUpdate,
                            onChanged: (v) {
                              setState(() => _holidayAutoUpdate = v);
                              _saveWindow();
                              refresh(() {});
                            }),
                        SwitchListTile(
                            title: const Text('静音',
                                style: TextStyle(
                                    color: GlassPalette.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                            value: _sound.muted,
                            onChanged: (v) {
                              _sound.configure(
                                  sound: _sound.sound,
                                  volume: _sound.volume,
                                  muted: v);
                              refresh(() {});
                            }),
                        Row(children: [
                          const Text('提示音'),
                          const SizedBox(width: 16),
                          Expanded(
                              child: DropdownButton<String>(
                            value: _sound.sound,
                            isExpanded: true,
                            items: [
                              for (final entry
                                  in SoundController.sounds.entries)
                                DropdownMenuItem(
                                    value: entry.key, child: Text(entry.value))
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                _sound.configure(
                                    sound: v,
                                    volume: _sound.volume,
                                    muted: _sound.muted);
                                refresh(() {});
                              }
                            },
                          )),
                          IconButton(
                              tooltip: '试听',
                              onPressed:
                                  _sound.muted ? null : () => _sound.play(),
                              icon: const Icon(Icons.play_arrow)),
                        ]),
                        Row(children: [
                          const Text('音量'),
                          Expanded(
                              child: Slider(
                                  value: _sound.volume,
                                  onChanged: (v) {
                                    _sound.configure(
                                        sound: _sound.sound,
                                        volume: v,
                                        muted: _sound.muted);
                                    refresh(() {});
                                  }))
                        ]),
                        TextButton(
                            onPressed: () => showLicensePage(
                                context: context, applicationName: '时钟与日历'),
                            child: const Text('开源致谢')),
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('完成'))
                  ],
                )));
  }

  Future<void> _restoreFromUserActivation() async {
    if (!mounted || _closingWindow || _hidingWindow) return;
    final wasVisible = _windowVisible;
    try {
      if (!_windowVisible) setState(() => _windowVisible = true);
      if (await windowManager.isMinimized()) await windowManager.restore();
      if (!mounted || _closingWindow || _hidingWindow) return;
      await windowManager.show();
    } catch (_) {
      if (mounted && _windowVisible != wasVisible) {
        setState(() => _windowVisible = wasVisible);
      }
      return;
    }
    // An explicit second launch or tray click may request focus; the native
    // window manager can decline. Never manipulate any other window.
    if (!mounted || _closingWindow || _hidingWindow) return;
    try {
      await windowManager.focus();
    } catch (_) {}
  }

  Future<void> _handleTrayAction(String action) async {
    if (!mounted) return;
    if (_reminderRoute?.isCurrent == true && action != 'exit') {
      if (action == 'toggle') await _restoreFromUserActivation();
      return;
    }
    if (action == 'exit') {
      await _quitWorkspace();
      return;
    }
    if (action == 'toggle') {
      if (await windowManager.isVisible() &&
          !await windowManager.isMinimized()) {
        if (!mounted || _closingWindow || _reminderRoute?.isCurrent == true) {
          return;
        }
        setState(() => _windowVisible = false);
        await windowManager.hide();
      } else {
        await _restoreFromUserActivation();
      }
      return;
    }
    if (action == 'top') {
      await _setTop(!_alwaysOnTop);
      return;
    }
    if (mounted) setState(() => _windowVisible = true);
    await windowManager.show();
    if (action == 'mini') {
      if (_isMini) {
        await _exitMini();
      } else {
        await _enterMini();
      }
      return;
    }
    if (_isMini) await _exitMini();
    if (!mounted) return;
    if (action == 'settings') {
      if (_closingWindow || _reminderRoute?.isCurrent == true) return;
      await _showWindowSettings();
      return;
    }
    setState(() {
      _showPomodoro = action == 'pomodoro';
      _showCountdown = action == 'countdown';
      _showStopwatch = action == 'stopwatch';
      _showAlarm = action == 'alarm';
    });
  }

  Future<void> _restoreFeatures() async {
    await Future.wait([
      _restorePomodoro(),
      _restoreAlarms(),
      _restoreCountdown(),
    ]);
    if (mounted && !_closingWindow) setState(() => _featuresReady = true);
  }

  Future<void> _restorePomodoro() async {
    final saved = await _pomodoroStore.load();
    if (!mounted || _closingWindow || _pomodoroChanged) return;

    // Restore settings / timer state / selection from the JSON backup first.
    if (saved != null) {
      _noteRecovery('专注', _pomodoroStore);
      _pomodoro.restore(saved);
    }

    // Task persistence now comes from the upstream Hive mechanism.
    try {
      await _taskHive.open();
      if (!mounted || _closingWindow) {
        await _taskHive.close();
        return;
      }
      if (_pomodoroChanged) return;
      final legacyRows = saved?['tasks'];
      final result =
          _taskHive.migrateFromLegacy(legacyRows is List ? legacyRows : null);
      final hiveTasks = _taskHive.loadTasks();
      _pomodoro.replaceTasksFromHive(hiveTasks,
          selectedId: saved?['selected'] as String?);
      if (result.hasCorrupt) {
        _taskMigrationNotice =
            '检测到 ${result.failed} 条损坏的旧任务数据，已跳过；原 JSON 数据保留未改动。';
      } else if (result.migrated > 0) {
        _taskMigrationNotice = '已将 ${result.migrated} 条任务迁移到本地持久化。';
      }
    } catch (_) {
      // Hive unavailable: keep the tasks already restored from the JSON backup
      // and tell the user rather than silently losing data.
      _taskMigrationNotice = '任务本地存储不可用，已回退读取 JSON 备份数据。';
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final workspaceIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    if (workspaceIsCurrent && _reminders.hasPending) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _kickReminders());
    }
  }

  void _refreshReminder() {
    final route = _reminderRoute;
    if (route == null || !mounted) return;
    final ticket = _reminderAboveAnotherDialog && !_reminders.hasAlarm
        ? null
        : _reminders.current;
    _showReminderTicket(ticket);
    if (ticket == null && route.isCurrent) {
      route.navigator?.pop();
    }
  }

  void _showReminderTicket(ReminderTicket? ticket) {
    if (identical(_visibleReminder.value, ticket)) return;
    _visibleReminder.value = ticket;
    // One consumer changes audio. Late operations recheck their lease rather
    // than sounding the previous dialog after it has been replaced.
    _reminderAudio = _reminderAudio.then((_) async {
      await _soundInitialization;
      if (!mounted) return;
      if (_soundingReminder != null && !identical(_soundingReminder, ticket)) {
        await _sound.stop();
        _soundingReminder = null;
      }
      if (!mounted ||
          _closingWindow ||
          ticket == null ||
          _reminderRoute?.isCurrent != true ||
          !_reminders.claimSound(ticket)) {
        return;
      }
      _soundingReminder = ticket;
      await _sound.play(loop: ticket.kind == ReminderKind.alarm);
    });
  }

  void _queueReminder(ReminderKind kind) {
    // Queue while a quit write is in flight. If that write fails, the app
    // remains running and must still show notifications delivered meanwhile.
    if (!mounted) return;
    if (kind == ReminderKind.alarm && !_reminders.hasAlarm) {
      _reminderExpandAttempts = 0;
    }
    _reminders.add(kind);
    _kickReminders();
  }

  void _kickReminders() {
    if (!mounted || _closingWindow || _hidingWindow) return;
    if (_reminderRoute != null) {
      if (!_windowVisible && _reminders.hasAlarm && !_revealingReminder) {
        unawaited(_revealExistingReminder());
      } else if (!_revealingReminder) {
        _refreshReminder();
      }
    } else if (_reminders.hasPending &&
        !_openingReminder &&
        !_restoringWindow &&
        !_switchingWindow &&
        _canCoverWorkspace) {
      unawaited(_openReminderRoute());
    }
  }

  bool get _canCoverWorkspace =>
      _reminders.hasAlarm || (ModalRoute.of(context)?.isCurrent ?? true);

  Future<void> _revealExistingReminder() async {
    _revealingReminder = true;
    try {
      await _revealWindowForAlert();
      if (mounted && !_closingWindow && !_hidingWindow) _refreshReminder();
    } finally {
      _revealingReminder = false;
    }
  }

  void _retryReminderExpand() {
    if (_reminderRevealRetry != null || _reminderExpandAttempts >= 2) return;
    _reminderExpandAttempts++;
    _reminderRevealRetry = Timer(
      Duration(milliseconds: 260 * _reminderExpandAttempts),
      () {
        _reminderRevealRetry = null;
        _kickReminders();
      },
    );
  }

  Future<void> _openReminderRoute() async {
    _openingReminder = true;
    try {
      await _soundInitialization;
      if (!mounted || _closingWindow || _hidingWindow || _restoringWindow) {
        return;
      }
      await _revealWindowForAlert();
      if (mounted &&
          !_closingWindow &&
          !_hidingWindow &&
          _isMini &&
          !_switchingWindow &&
          _reminders.hasPending) {
        // Recover a transient native geometry error without spinning or
        // covering a 100px capsule with inaccessible controls.
        _retryReminderExpand();
      }
      if (!mounted ||
          _closingWindow ||
          _hidingWindow ||
          _switchingWindow ||
          _isMini ||
          !_reminders.hasPending ||
          !_canCoverWorkspace) {
        return;
      }
      _reminderRevealRetry?.cancel();
      _reminderRevealRetry = null;
      _reminderExpandAttempts = 0;
      final navigator = Navigator.of(context, rootNavigator: true);
      _reminderAboveAnotherDialog =
          !(ModalRoute.of(context)?.isCurrent ?? true);
      final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => ValueListenableBuilder<ReminderTicket?>(
          valueListenable: _visibleReminder,
          builder: (context, ticket, _) => ticket == null
              ? const SizedBox.shrink()
              : KeyedSubtree(
                  key: ObjectKey(ticket),
                  child: _reminderPanel(ticket),
                ),
        ),
      );
      _reminderRoute = route;
      final finished = navigator.push(route);
      _refreshReminder();
      // Wait for our own route to leave the overlay, not the active
      // workspace route or an unrelated draft's modal.
      await finished;
      await route.completed;
      if (mounted && identical(_reminderRoute, route)) {
        _reminderRoute = null;
        _reminderAboveAnotherDialog = false;
        _showReminderTicket(null);
      }
    } finally {
      _openingReminder = false;
    }
    _kickReminders();
  }

  Widget _reminderPanel(ReminderTicket ticket) {
    if (ticket.kind == ReminderKind.alarm && _alarms.queue.isNotEmpty) {
      return ListenableBuilder(
        listenable: _alarms,
        builder: (context, _) => _alarms.queue.isEmpty
            ? const SizedBox.shrink()
            : AlarmReminder(
                name: _alarms.queue.first.name,
                waiting: _alarms.queue.length - 1,
                onRespond: (snooze) => _finishReminder(ticket, snooze: snooze),
              ),
      );
    }
    final countdown = ticket.kind == ReminderKind.countdown;
    final summary = ticket.count == 1
        ? (countdown ? '设定的时间已到。' : '一个专注或休息阶段已结束。')
        : (countdown
            ? '有 ${ticket.count} 次倒计时已结束。'
            : '有 ${ticket.count} 个专注或休息阶段已结束。');
    return PopScope(
      canPop: false,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _finishReminder(ticket),
        },
        child: AlertDialog(
          title: Text(countdown ? '倒计时结束' : '番茄钟阶段完成'),
          content: Text(summary),
          actions: [
            FilledButton(
              autofocus: true,
              onPressed: () => _finishReminder(ticket),
              child: const Text('知道了'),
            ),
          ],
        ),
      ),
    );
  }

  void _finishReminder(ReminderTicket ticket, {bool snooze = false}) {
    if (!mounted ||
        _closingWindow ||
        _reminderRoute?.isCurrent != true ||
        !_reminders.complete(ticket)) {
      return;
    }
    if (ticket.kind == ReminderKind.alarm && _alarms.queue.isNotEmpty) {
      if (snooze) {
        _alarms.snooze();
      } else {
        _alarms.stop();
      }
      if (_alarms.queue.isNotEmpty) _reminders.add(ReminderKind.alarm);
    }
    _refreshReminder();
  }

  bool _tryCloseReminder() {
    final ticket = _visibleReminder.value;
    if (ticket == null || _reminderRoute?.isCurrent != true) return false;
    // A repeating alarm cannot disappear into the tray while it is ringing.
    // Ordinary notices act like other modal confirmations on native close.
    if (ticket.kind != ReminderKind.alarm) _finishReminder(ticket);
    return true;
  }

  Future<void> _restoreAlarms() async {
    final saved = await _alarmStore.load();
    // A recovered alarm can ring synchronously. Respect saved sound/mute
    // before it makes a playback request, without delaying window startup.
    await _soundInitialization;
    if (mounted && !_closingWindow && !_alarmChanged && saved != null) {
      _noteRecovery('闹钟', _alarmStore);
      _alarms.restore(saved);
    }
  }

  Future<void> _restoreCountdown() async {
    final saved = await _countdownStore.load();
    if (mounted && !_closingWindow && !_countdownChanged && saved != null) {
      _noteRecovery('倒计时', _countdownStore);
      _countdown.restore(saved);
    }
  }

  @override
  void dispose() {
    _reminderRevealRetry?.cancel();
    _reminders.dispose();
    _visibleReminder.dispose();
    windowManager.removeListener(this);
    _instanceChannel.setMethodCallHandler(null);
    screenRetriever.removeListener(this);
    _windowSaveTimer?.cancel();
    _displayPollTimer?.cancel();
    _windowGlass.setChangedListener(null);
    _trayTimers.dispose();
    _countdown.removeListener(_refreshTrayTimers);
    _pomodoro.removeListener(_refreshTrayTimers);
    _stopwatch.removeListener(_refreshTrayTimers);
    unawaited(_tray.dispose());
    _sound.removeListener(_saveSound);
    _sound.dispose();
    _countdown.removeListener(_countdownActivityChanged);
    _pomodoro.removeListener(_pomodoroActivityChanged);
    if (_pomodoroChanged) _pomodoroStore.save(_pomodoro.snapshot());
    _pomodoro.dispose();
    unawaited(_taskHive.close());
    if (_alarmChanged) _alarmStore.save(_alarms.snapshot());
    _alarms.dispose();
    if (_countdownChanged) _countdownStore.save(_countdown.snapshot());
    _countdown.dispose();
    _stopwatch.dispose();
    _agenda.dispose();
    _calendarController.dispose();
    _enter.dispose();
    super.dispose();
  }

  @override
  void onWindowResize() {
    _evaluateSize();
  }

  Future<void> _evaluateSize() async {
    if (_switchingWindow || _restoringWindow) return;
    final geometryVersion = _windowGeometryVersion;
    final size = await windowManager.getSize();
    if (!mounted ||
        _switchingWindow ||
        _restoringWindow ||
        geometryVersion != _windowGeometryVersion) {
      return;
    }
    if (!_isMini && size.width <= _enterMiniWidth) {
      _enterMini();
    } else if (_isMini && size.width >= _exitMiniWidth) {
      _exitMini();
    }
  }

  Future<void> _enterMini({
    bool capsule = false,
    bool preferPomodoro = false,
    bool preferStopwatch = false,
  }) async {
    if (_isMini || _switchingWindow || _reminderRoute?.isCurrent == true) {
      return;
    }
    _windowGeometryVersion++;
    _switchingWindow = true;
    try {
      final currentBounds = await windowManager.getBounds();
      _fullBounds = updateFullWindowBounds(
        _fullBounds,
        currentBounds,
        miniThreshold: _enterMiniWidth,
      );
    } catch (_) {}
    if (!mounted) {
      _switchingWindow = false;
      return;
    }
    try {
      setState(() {
        _isMini = true;
        _isCapsule = capsule;
        _capsuleStopwatch = capsule && preferStopwatch;
        _capsulePomodoro = capsule && !preferStopwatch && preferPomodoro;
      });
      await windowManager.setAsFrameless();
      await windowManager.setHasShadow(false);
      await _windowGlass.setMiniMode(true);
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSize(
          capsule ? const Size(360, 100) : const Size(_miniSize, _miniSize));
      try {
        await windowManager.setAlignment(Alignment.topRight);
      } catch (_) {
        // Failure to read the work area does not make the mini window unusable.
        // Keep its current monitor position and leave the expand button active.
      }
    } finally {
      _switchingWindow = false;
    }
    if (_expandAfterMiniTransition && _isMini && mounted) {
      _expandAfterMiniTransition = false;
      await _exitMini();
      return;
    }
    _expandAfterMiniTransition = false;
    await _configureWindowBackdrop();
    await _saveWindow();
    _kickReminders();
  }

  Future<void> _exitMini() async {
    if (!_isMini) return;
    if (_switchingWindow) {
      _expandAfterMiniTransition = true;
      return;
    }
    _windowGeometryVersion++;
    _switchingWindow = true;
    try {
      await _windowGlass.setMiniMode(false);
      await windowManager.setTitleBarStyle(TitleBarStyle.normal);
      await windowManager.setBackgroundColor(Colors.transparent);
      await windowManager.setAlwaysOnTop(_alwaysOnTop);
      if (_fullBounds != null) {
        await _setVisibleBounds(_fullBounds!);
      } else {
        await windowManager.setSize(const Size(1120, 760));
        try {
          await windowManager.setAlignment(Alignment.center);
        } catch (_) {}
      }
      // Wait until the native restore has been issued before presenting the
      // full workspace. Flutter's size event can still arrive on a later frame.
      if (mounted) {
        setState(() {
          _isMini = false;
          _isCapsule = false;
        });
      }
    } finally {
      _switchingWindow = false;
    }
    if (!mounted) return;
    await _configureWindowBackdrop();
    await _saveWindow();
    _kickReminders();
  }

  void _selectWorkspace(_WorkspacePage page, {bool toggle = false}) {
    if (!mounted) return;
    setState(() {
      final stopwatch = page == _WorkspacePage.stopwatch;
      final alarms = page == _WorkspacePage.alarm;
      final countdown = page == _WorkspacePage.countdown;
      final focus = page == _WorkspacePage.focus;
      _showStopwatch = stopwatch && (!toggle || !_showStopwatch);
      _showAlarm = alarms && (!toggle || !_showAlarm);
      _showCountdown = countdown && (!toggle || !_showCountdown);
      _showPomodoro = focus && (!toggle || !_showPomodoro);
    });
  }

  void _showCalendarDate(DateTime date) {
    _calendarController.jumpTo(date);
    _selectWorkspace(_WorkspacePage.calendar);
  }

  bool get _mayUseWorkspaceActions =>
      mounted &&
      !_isMini &&
      _windowVisible &&
      !_switchingWindow &&
      !_closingWindow &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  bool get _hasActiveCountdown =>
      _countdown.state.status == CountdownStatus.running ||
      _countdown.state.status == CountdownStatus.paused;

  Future<void> _openAgenda() async {
    if (!_mayUseWorkspaceActions) return;
    await showAgendaDialog(context,
        controller: _agenda, initialDate: _calendarController.selectedDate);
  }

  Future<void> _openWorldTime() async {
    if (!_mayUseWorkspaceActions) return;
    await showWorldTimeDialog(
      context,
      initialCityKey: _worldTimeCityKey,
      onCityChanged: (key) {
        if (!mounted ||
            _closingWindow ||
            !isWorldTimeCityKey(key) ||
            _worldTimeCityKey == key) return;
        _worldTimeCityKey = key;
        unawaited(_saveWindow());
      },
    );
  }

  Future<void> _openDateTools() async {
    if (!_mayUseWorkspaceActions) return;
    final target = await showDateToolsDialog(context,
        initialDate: _calendarController.selectedDate);
    if (target != null && _mayUseWorkspaceActions) {
      _showCalendarDate(target);
    }
  }

  Future<void> _openHolidayTools() async {
    if (!_mayUseWorkspaceActions) return;
    final target = await showHolidayToolsDialog(context,
        initialDate: _calendarController.selectedDate);
    if (target != null && _mayUseWorkspaceActions) {
      _showCalendarDate(target);
    }
  }

  Future<void> _openQuickGuide() async {
    if (!_mayUseWorkspaceActions) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('欢迎使用 CHRONO'),
        content: const SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _GuideItem(
                    icon: Icons.calendar_today_rounded,
                    heading: '先看今天',
                    description: '查看公历和农历。用 Ctrl+K 输入日期直达那一天，或搜索「下次放假与补班」。'),
                _GuideItem(
                    icon: Icons.checklist_rounded,
                    heading: '记一件事',
                    description: 'Ctrl+N 打开选中日的日程。待办保存在这台电脑，不会同步或弹出提醒。'),
                _GuideItem(
                    icon: Icons.timer_outlined,
                    heading: '给自己留一段专注时间',
                    description: '专注适合分段工作，倒计时适合一次定时，秒表圈记录可复制到表格。计时可缩成桌面胶囊。'),
                _GuideItem(
                    icon: Icons.public_rounded,
                    heading: '约一个跨时区时间',
                    description: '从更多功能打开世界时钟，预览别的城市几点钟，或是不是第二天。'),
                _GuideItem(
                    icon: Icons.date_range_rounded,
                    heading: '算两天相隔多久',
                    description: '用日期计算比较两天，或向前、向后推算日期，然后可跳到日历。'),
                _GuideItem(
                    icon: Icons.notifications_none_rounded,
                    heading: '设置闹钟时',
                    description: '留在托盘仍可响铃；完全退出应用或关机后不会响铃。'),
                Text('键盘操作：Ctrl+1–5 切换五个页面，Ctrl+K 快捷面板，F1 再看本指南。'),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _openCommands() async {
    if (!_mayUseWorkspaceActions || _commandsOpen) return;
    _commandsOpen = true;
    try {
      final choices = <ChronoCommand>[
        ChronoCommand(
          icon: Icons.calendar_today_rounded,
          title: '日历',
          subtitle: '打开时钟和月历，保留当前选中日',
          keywords: 'rili clock calendar shizhong',
          shortcut: 'Ctrl+1',
          invoke: () => _selectWorkspace(_WorkspacePage.calendar),
        ),
        ChronoCommand(
          icon: Icons.today_outlined,
          title: '回到今天',
          subtitle: '在日历中定位当前日期',
          keywords: 'today jintian 日期',
          invoke: () => _showCalendarDate(DateTime.now()),
        ),
        ChronoCommand(
          icon: Icons.edit_calendar_rounded,
          title: '打开选中日的日程',
          subtitle: '查看、新建和完成本地待办',
          keywords: 'agenda event reminder schedule richeng 待办 计划',
          shortcut: 'Ctrl+N',
          invoke: _openAgenda,
        ),
        ChronoCommand(
          icon: Icons.beach_access_rounded,
          title: '下次放假与补班',
          subtitle: '从选中日期查起，含当天，依据随包标记',
          keywords: '休班 假期 调休 节假日 holiday next workday fangjia buban',
          invoke: _openHolidayTools,
        ),
        ChronoCommand(
          icon: Icons.public_rounded,
          title: '世界时钟',
          subtitle: '查看城市时间，预览时差和跨日',
          keywords: 'world timezone utc city 时区 时差 shijie',
          invoke: _openWorldTime,
        ),
        ChronoCommand(
          icon: Icons.date_range_rounded,
          title: '日期计算',
          subtitle: '比较两天间隔，或按天数推算日期',
          keywords: 'date calculator span days interval riqi 天数 日期差 还剩几天',
          invoke: _openDateTools,
        ),
        ChronoCommand(
          icon: Icons.timer_outlined,
          title: '秒表',
          subtitle: '连续计时和计圈',
          keywords: 'stopwatch miaobiao',
          shortcut: 'Ctrl+2',
          invoke: () => _selectWorkspace(_WorkspacePage.stopwatch),
        ),
        ChronoCommand(
          icon: Icons.alarm_rounded,
          title: '闹钟',
          subtitle: '查看和设置本地提醒',
          keywords: 'alarm naozhong notification',
          shortcut: 'Ctrl+3',
          invoke: () => _selectWorkspace(_WorkspacePage.alarm),
        ),
        ChronoCommand(
          icon: Icons.hourglass_bottom_rounded,
          title: '倒计时',
          subtitle: '打开倒计时与自定义时长',
          keywords: 'countdown timer daojishi',
          shortcut: 'Ctrl+4',
          invoke: () => _selectWorkspace(_WorkspacePage.countdown),
        ),
        ChronoCommand(
          icon: Icons.spa_outlined,
          title: '专注',
          subtitle: '进入番茄钟和专注任务',
          keywords: 'focus pomodoro zhuanzhu 番茄钟 timer',
          shortcut: 'Ctrl+5',
          invoke: () => _selectWorkspace(_WorkspacePage.focus),
        ),
        if (_featuresReady && !_hasActiveCountdown)
          for (final minutes in _countdown.presets.toSet())
            ChronoCommand(
              icon: Icons.play_circle_outline_rounded,
              title: '$minutes 分钟倒计时',
              subtitle: '用这一时长立即开始',
              keywords: 'timer quick $minutes 计时 daojishi 预设',
              invoke: () {
                _selectWorkspace(_WorkspacePage.countdown);
                // A restored or newly running timer always takes precedence.
                if (!_featuresReady || _hasActiveCountdown) return;
                _countdown
                    .setDuration(minutes * Duration.millisecondsPerMinute);
                _countdown.start();
              },
            ),
        ChronoCommand(
          icon: Icons.picture_in_picture_alt_rounded,
          title: '迷你时钟',
          subtitle: '缩为桌面时钟；计时继续运行',
          keywords: 'mini widget mini shizhong 挂件',
          invoke: _toggleMini,
        ),
        ChronoCommand(
          icon: Icons.tune_rounded,
          title: '窗口设置',
          subtitle: '调整声音、时间格式、置顶或托盘',
          keywords: 'settings sound settings shezhi',
          invoke: _showWindowSettings,
        ),
        ChronoCommand(
          icon: Icons.help_outline_rounded,
          title: '快速上手',
          subtitle: '查看常用操作和键盘快捷键',
          keywords: 'help guide welcome huanying bangzhu 指南',
          shortcut: 'F1',
          invoke: _openQuickGuide,
        ),
      ];
      final selected = await showChronoCommands(context,
          commands: choices,
          commandForDate: (date) => ChronoCommand(
                icon: Icons.event_available_outlined,
                title: '跳到 ${date.year} 年 ${date.month} 月 ${date.day} 日',
                subtitle: '在日历中选择这一天',
                keywords: 'date jump',
                invoke: () => _showCalendarDate(date),
              ));
      // Pop the old overlay before a selected command opens another dialog.
      if (mounted && selected != null) {
        await Future<void>.delayed(Duration.zero);
        if (_mayUseWorkspaceActions) selected.invoke();
      }
    } finally {
      _commandsOpen = false;
    }
  }

  void _toggleMini() {
    if (_isMini) {
      _exitMini();
    } else {
      _enterMini();
    }
  }

  @override
  Widget build(BuildContext context) {
    final miniView = _isMini
        ? _isCapsule
            ? TimerCapsule(
                countdown: _countdown,
                pomodoro: _pomodoro,
                stopwatch: _stopwatch,
                preferStopwatch: _capsuleStopwatch,
                preferPomodoro: _capsulePomodoro,
                controlsEnabled: _featuresReady || _capsuleStopwatch,
                nativeBackdrop: _nativeBackdropConfigured,
                onExpand: _exitMini)
            : MiniClockView(
                onExpand: _toggleMini,
                onClose: () => windowManager.close(),
                use24Hour: _use24Hour,
                showSeconds: _showSeconds,
                smoothSeconds: _smoothSeconds,
                nativeBackdrop: _nativeBackdropConfigured,
              )
        : const SizedBox.shrink();
    final mainView = _MainView(
      onMini: _toggleMini,
      nativeBackdrop: _nativeBackdropConfigured,
      use24Hour: _use24Hour,
      showSeconds: _showSeconds,
      smoothSeconds: _smoothSeconds,
      holidayAutoUpdate: _holidayAutoUpdate && !_isMini,
      calendarController: _calendarController,
      agenda: _agenda,
      holidayCache: _holidayCache,
      featuresReady: _featuresReady,
      showStopwatch: _showStopwatch,
      showCountdown: _showCountdown,
      showAlarm: _showAlarm,
      showPomodoro: _showPomodoro,
      taskMigrationNotice: _taskMigrationNotice,
      stopwatch: _stopwatch,
      countdown: _countdown,
      alarms: _alarms,
      pomodoro: _pomodoro,
      onToggleStopwatch: () =>
          _selectWorkspace(_WorkspacePage.stopwatch, toggle: true),
      onToggleCountdown: () =>
          _selectWorkspace(_WorkspacePage.countdown, toggle: true),
      onToggleAlarm: () => _selectWorkspace(_WorkspacePage.alarm, toggle: true),
      onTogglePomodoro: () =>
          _selectWorkspace(_WorkspacePage.focus, toggle: true),
      onShowClock: () => _selectWorkspace(_WorkspacePage.calendar),
      onCommands: _openCommands,
      onWorldTime: _openWorldTime,
      onDateTools: _openDateTools,
      onQuickGuide: _openQuickGuide,
      onOpenActivity: (activity) => _selectWorkspace(switch (activity) {
        ChronoActivity.countdown => _WorkspacePage.countdown,
        ChronoActivity.focus => _WorkspacePage.focus,
        ChronoActivity.stopwatch => _WorkspacePage.stopwatch,
      }),
      onSettings: _showWindowSettings,
      onCapsule: () {
        // The visible timer takes precedence. From the calendar, keep an
        // already active focus/countdown, then fall back to a running stopwatch.
        final useStopwatch = _showStopwatch ||
            (!_showCountdown &&
                !_showPomodoro &&
                !_pomodoro.state.isRunning &&
                !_hasActiveCountdown &&
                _stopwatch.state.status == StopwatchStatus.running);
        final usePomodoro = !useStopwatch &&
            (_showPomodoro || (!_showCountdown && _pomodoro.state.isRunning));
        _selectWorkspace(useStopwatch
            ? _WorkspacePage.stopwatch
            : usePomodoro
                ? _WorkspacePage.focus
                : _WorkspacePage.countdown);
        _enterMini(
          capsule: true,
          preferPomodoro: usePomodoro,
          preferStopwatch: useStopwatch,
        );
      },
    );
    return Offstage(
      offstage: !_windowVisible,
      child: IgnorePointer(
        ignoring: _closingWindow,
        child: FadeTransition(
          opacity: _fade,
          child: ScaleTransition(
            scale: _scale,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Offstage(
                  offstage: _isMini,
                  child: LayoutBuilder(
                    builder: (context, constraints) => OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: _isMini
                          ? (_fullBounds?.width ?? 1120)
                          : constraints.maxWidth,
                      maxWidth: _isMini
                          ? (_fullBounds?.width ?? 1120)
                          : constraints.maxWidth,
                      minHeight: _isMini
                          ? (_fullBounds?.height ?? 760)
                          : (constraints.maxHeight < 200
                              ? 200
                              : constraints.maxHeight),
                      maxHeight: _isMini
                          ? (_fullBounds?.height ?? 760)
                          : (constraints.maxHeight < 200
                              ? 200
                              : constraints.maxHeight),
                      child: TickerMode(
                        enabled: !_isMini && _windowVisible,
                        child: ExcludeFocus(
                          excluding: _isMini || !_windowVisible,
                          child: CallbackShortcuts(
                            bindings: _isMini || !_windowVisible
                                ? {}
                                : {
                                    const SingleActivator(
                                        LogicalKeyboardKey.keyK,
                                        control: true,
                                        includeRepeats: false): _openCommands,
                                    const SingleActivator(
                                        LogicalKeyboardKey.keyN,
                                        control: true,
                                        includeRepeats: false): _openAgenda,
                                    const SingleActivator(LogicalKeyboardKey.f1,
                                        includeRepeats: false): _openQuickGuide,
                                    for (final (key, page) in const [
                                      (
                                        LogicalKeyboardKey.digit1,
                                        _WorkspacePage.calendar
                                      ),
                                      (
                                        LogicalKeyboardKey.digit2,
                                        _WorkspacePage.stopwatch
                                      ),
                                      (
                                        LogicalKeyboardKey.digit3,
                                        _WorkspacePage.alarm
                                      ),
                                      (
                                        LogicalKeyboardKey.digit4,
                                        _WorkspacePage.countdown
                                      ),
                                      (
                                        LogicalKeyboardKey.digit5,
                                        _WorkspacePage.focus
                                      ),
                                    ])
                                      SingleActivator(key, control: true): () {
                                        if (_mayUseWorkspaceActions) {
                                          _selectWorkspace(page);
                                        }
                                      },
                                  },
                            child: Focus(autofocus: true, child: mainView),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (_isMini)
                  TickerMode(enabled: _windowVisible, child: miniView),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuitWriteFailure implements Exception {
  const _QuitWriteFailure(this.labels);

  final List<String> labels;
}

/// 完整界面：问候顶栏 + 时钟 / 日历（宽屏左右、窄屏上下）。
class _MainView extends StatelessWidget {
  const _MainView(
      {required this.onMini,
      required this.nativeBackdrop,
      required this.use24Hour,
      required this.showSeconds,
      required this.smoothSeconds,
      required this.holidayAutoUpdate,
      required this.calendarController,
      required this.agenda,
      required this.holidayCache,
      required this.featuresReady,
      required this.showStopwatch,
      required this.showCountdown,
      required this.showAlarm,
      required this.showPomodoro,
      required this.taskMigrationNotice,
      required this.stopwatch,
      required this.countdown,
      required this.alarms,
      required this.pomodoro,
      required this.onToggleStopwatch,
      required this.onToggleCountdown,
      required this.onToggleAlarm,
      required this.onTogglePomodoro,
      required this.onShowClock,
      required this.onSettings,
      required this.onCommands,
      required this.onWorldTime,
      required this.onDateTools,
      required this.onQuickGuide,
      required this.onOpenActivity,
      required this.onCapsule});

  final VoidCallback onMini;
  final bool nativeBackdrop;
  final bool use24Hour;
  final bool showSeconds;
  final bool smoothSeconds;
  final bool holidayAutoUpdate;
  final CalendarController calendarController;
  final AgendaController agenda;
  final Directory holidayCache;
  final bool featuresReady;
  final bool showStopwatch;
  final bool showCountdown;
  final bool showAlarm;
  final bool showPomodoro;
  final String? taskMigrationNotice;
  final StopwatchController stopwatch;
  final CountdownController countdown;
  final AlarmController alarms;
  final PomodoroController pomodoro;
  final VoidCallback onToggleStopwatch;
  final VoidCallback onToggleCountdown;
  final VoidCallback onToggleAlarm;
  final VoidCallback onTogglePomodoro;
  final VoidCallback onShowClock;
  final VoidCallback onSettings;
  final VoidCallback onCommands;
  final VoidCallback onWorldTime;
  final VoidCallback onDateTools;
  final VoidCallback onQuickGuide;
  final ValueChanged<ChronoActivity> onOpenActivity;
  final VoidCallback onCapsule;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);

    final isClockSelected =
        !showStopwatch && !showAlarm && !showCountdown && !showPomodoro;
    final navItems = <Widget>[
      _ModeTab(
        label: '日历',
        tooltip: '时钟日历',
        selected: isClockSelected,
        onTap: onShowClock,
      ),
      _ModeTab(
        label: '秒表',
        tooltip: '秒表',
        selected: showStopwatch,
        onTap: onToggleStopwatch,
      ),
      _ModeTab(
        label: '闹钟',
        selected: showAlarm,
        onTap: onToggleAlarm,
      ),
      _ModeTab(
        label: '倒计时',
        selected: showCountdown,
        onTap: onToggleCountdown,
      ),
      _ModeTab(
        label: '专注',
        selected: showPomodoro,
        onTap: onTogglePomodoro,
      ),
    ];
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (featuresReady)
          ChronoActivityIndicator(
            countdown: countdown,
            pomodoro: pomodoro,
            stopwatch: stopwatch,
            compact: size.width < 980,
            onOpen: onOpenActivity,
          ),
        IconButton(
          tooltip: '快捷面板（Ctrl+K）',
          onPressed: onCommands,
          icon: const Icon(Icons.search_rounded),
        ),
        IconButton(
          tooltip: '迷你模式',
          onPressed: onMini,
          icon: const Icon(Icons.picture_in_picture_alt_rounded),
        ),
        PopupMenuButton<_MoreAction>(
          tooltip: '更多功能',
          icon: const Icon(Icons.more_horiz_rounded),
          onSelected: (action) {
            switch (action) {
              case _MoreAction.alarm:
                onToggleAlarm();
                break;
              case _MoreAction.countdown:
                onToggleCountdown();
                break;
              case _MoreAction.pomodoro:
                onTogglePomodoro();
                break;
              case _MoreAction.capsule:
                onCapsule();
                break;
              case _MoreAction.worldTime:
                onWorldTime();
                break;
              case _MoreAction.dateTools:
                onDateTools();
                break;
              case _MoreAction.quickGuide:
                onQuickGuide();
                break;
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: _MoreAction.alarm,
              child: ListTile(
                  leading: Icon(Icons.alarm_rounded),
                  title: Text('闹钟'),
                  dense: true),
            ),
            PopupMenuItem(
              value: _MoreAction.countdown,
              child: ListTile(
                  leading: Icon(Icons.hourglass_bottom_rounded),
                  title: Text('倒计时'),
                  dense: true),
            ),
            PopupMenuItem(
              value: _MoreAction.pomodoro,
              child: ListTile(
                  leading: Icon(Icons.spa_outlined),
                  title: Text('番茄钟'),
                  dense: true),
            ),
            PopupMenuItem(
              value: _MoreAction.worldTime,
              child: ListTile(
                  leading: Icon(Icons.public_rounded),
                  title: Text('世界时钟'),
                  dense: true),
            ),
            PopupMenuItem(
              value: _MoreAction.dateTools,
              child: ListTile(
                  leading: Icon(Icons.date_range_rounded),
                  title: Text('日期计算'),
                  dense: true),
            ),
            PopupMenuItem(
              value: _MoreAction.capsule,
              child: ListTile(
                leading: Icon(Icons.horizontal_rule_rounded),
                title: Text('计时胶囊'),
                dense: true,
              ),
            ),
            PopupMenuDivider(),
            PopupMenuItem(
              value: _MoreAction.quickGuide,
              child: ListTile(
                  leading: Icon(Icons.help_outline_rounded),
                  title: Text('快速上手'),
                  dense: true),
            ),
          ],
        ),
        IconButton(
          tooltip: '窗口设置',
          onPressed: onSettings,
          icon: const Icon(Icons.tune_rounded),
        ),
      ],
    );
    final navigation = Row(mainAxisSize: MainAxisSize.min, children: navItems);

    final header = Padding(
      padding: EdgeInsets.fromLTRB(
        size.width >= 840 ? 30 : 18,
        12,
        size.width >= 840 ? 30 : 18,
        10,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 900) {
            return Row(
              children: [
                const SizedBox(width: 220, child: _GreetingHeader()),
                const Spacer(),
                navigation,
                const SizedBox(width: 16),
                actions,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(child: _GreetingHeader()),
                  actions,
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: navigation,
              ),
            ],
          );
        },
      ),
    );

    final Widget? secondaryFeature = showPomodoro
        ? PomodoroView(
            controller: pomodoro,
            persistenceNotice: taskMigrationNotice,
          )
        : showAlarm
            ? AlarmView(controller: alarms)
            : showCountdown
                ? CountdownView(controller: countdown)
                : null;

    return Material(
      color: Colors.transparent,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: nativeBackdrop
                ? GlassPalette.windowTint
                : GlassPalette.fallback,
          ),
          SafeArea(
            child: Column(
              children: [
                header,
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 30),
                  child: Divider(height: 1, color: GlassPalette.edgeSoft),
                ),
                Expanded(
                  child: IndexedStack(
                    index: secondaryFeature == null ? 0 : 1,
                    children: [
                      TickerMode(
                        enabled: secondaryFeature == null,
                        child: ClockWorkspace(
                          clock: ClockWidget(
                            use24Hour: use24Hour,
                            showSeconds: showSeconds,
                            smoothSeconds: smoothSeconds,
                          ),
                          calendar: CalendarWidget(
                            autoUpdate: holidayAutoUpdate,
                            controller: calendarController,
                            agenda: agenda,
                            cacheDirectory: holidayCache,
                          ),
                          stopwatch: StopwatchView(controller: stopwatch),
                          showStopwatch: showStopwatch,
                        ),
                      ),
                      TickerMode(
                        enabled: secondaryFeature != null,
                        child: secondaryFeature == null
                            ? const SizedBox.shrink()
                            : Stack(
                                fit: StackFit.expand,
                                children: [
                                  ExcludeFocus(
                                    excluding: !featuresReady,
                                    child: IgnorePointer(
                                      ignoring: !featuresReady,
                                      child: secondaryFeature,
                                    ),
                                  ),
                                  if (!featuresReady)
                                    Center(
                                      child: Material(
                                        borderRadius: BorderRadius.circular(13),
                                        color: GlassPalette.fallbackRaised,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 20, vertical: 13),
                                          child: Semantics(
                                            liveRegion: true,
                                            child: const Text('正在读取本地记录…'),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _WorkspacePage { calendar, stopwatch, alarm, countdown, focus }

class _GuideItem extends StatelessWidget {
  const _GuideItem({
    required this.icon,
    required this.heading,
    required this.description,
  });

  final IconData icon;
  final String heading;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(heading, style: theme.textTheme.titleSmall),
              const SizedBox(height: 3),
              Text(description, style: theme.textTheme.bodyMedium),
            ]),
          ),
        ],
      ),
    );
  }
}

enum _MoreAction {
  alarm,
  countdown,
  pomodoro,
  capsule,
  worldTime,
  dateTools,
  quickGuide
}

class _GreetingHeader extends StatefulWidget {
  const _GreetingHeader();

  @override
  State<_GreetingHeader> createState() => _GreetingHeaderState();
}

class _GreetingHeaderState extends State<_GreetingHeader> {
  late DateTime _now = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final date =
        '${_now.year}.${_twoDigits(_now.month)}.${_twoDigits(_now.day)}  ·  ${weekdays[_now.weekday - 1]}';
    return Row(
      children: [
        Container(
          width: 3,
          height: 34,
          decoration: BoxDecoration(
            color: GlassPalette.accentDeep,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 11),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'CHRONO',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: GlassPalette.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  fontVariations: [FontVariation('wght', 700)],
                  letterSpacing: 1.8,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                date,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: GlassPalette.mutedInk,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontVariations: [FontVariation('wght', 470)],
                  letterSpacing: .3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String? tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? label,
      waitDuration: const Duration(milliseconds: 450),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: selected
                        ? GlassPalette.accentDeep
                        : GlassPalette.mutedInk,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                SizedBox(
                  width: 20,
                  height: 2,
                  child: ColoredBox(
                    color:
                        selected ? GlassPalette.accentDeep : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
