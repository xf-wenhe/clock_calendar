// Task fields adapted from turboc/pomodoro lib/models/task.dart, MIT.
// Licenses: third_party/pomodoro-focus/LICENSE, third_party/turboc-pomodoro/LICENSE.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_clock.dart';
import 'pomodoro_engine.dart';
import 'pomodoro_history.dart';
import 'pomodoro_persistence.dart';
import 'pomodoro_phase.dart';
import 'pomodoro_timer_state.dart';
import 'settings_state.dart';

typedef _TickNative = Uint64 Function();
typedef _TickDart = int Function();

class _MonotonicClock implements AppClock {
  final Stopwatch _fallback = Stopwatch()..start();
  late final int Function() _ticks = Platform.isWindows
      ? DynamicLibrary.open('kernel32.dll')
          .lookupFunction<_TickNative, _TickDart>('GetTickCount64')
      : () => _fallback.elapsedMilliseconds;
  @override
  DateTime now() => DateTime.utc(2000).add(Duration(milliseconds: _ticks()));
  void dispose() => _fallback.stop();
}

class PomodoroTask {
  final String id, title;
  final bool completed;
  final DateTime createdAt;
  const PomodoroTask(
      {required this.id,
      required this.title,
      required this.completed,
      required this.createdAt});
}

class PomodoroController extends ChangeNotifier {
  PomodoroController(
      {AppClock? clock,
      AppClock? wallClock,
      this.onChanged,
      this.onTasksChanged,
      this.onCompleted,
      bool autoTick = true})
      : _clock = clock ?? _MonotonicClock(),
        _wallClock = wallClock ?? clock ?? const SystemClock() {
    _displayDate = today;
    _engine = _makeEngine();
    if (autoTick) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    }
  }
  final AppClock _clock;
  final AppClock _wallClock;
  late DateTime _displayDate;
  PomodoroHistory _history = PomodoroHistory();
  bool _completionPending = false;

  // Monotonic observations are distinct from the wall dates used for display.
  // Preserve the timer's original deadline catch-up after sleep, but never
  // record work that started before the end of a long observation gap.
  static const _observationLimit = Duration(minutes: 1);
  DateTime? _observedAt, _gapEnd;
  bool _restoredInterruption = false;

  void _observe() {
    final previous = _observedAt;
    final now = _clock.now();
    if (previous != null && now.difference(previous) > _observationLimit) {
      _gapEnd = now;
    }
    _observedAt = now;
  }

  bool _interrupted(DateTime? start) =>
      _restoredInterruption ||
      (_gapEnd != null && start != null && start.isBefore(_gapEnd!));

  bool get interruptedWork =>
      state.phase == PomodoroPhase.work &&
      !state.isInitial &&
      _interrupted(state.sessionStartTime);

  DateTime get today => focusDate(_wallClock.now());
  int get dailyGoal => _history.goal;
  bool get recordsFocus => _history.enabled;
  bool get hasFocusRecords => _history.hasData;
  FocusDay focusDay(DateTime day) => _history.on(day);
  List<FocusEntry> focusEntries(DateTime day) => _history.entries(day);

  void clearFocusRecords() {
    _settleDeadline();
    _history.clear();
    _changed();
  }

  final void Function(Map<String, Object?>)? onChanged;

  /// A separate immutable snapshot for Hive. Timer ticks, selection changes,
  /// restores and migrations must not submit a task list to the write queue.
  final void Function(List<PomodoroTask>)? onTasksChanged;
  final VoidCallback? onCompleted;
  SettingsState _settings = const SettingsState();
  late PomodoroEngine _engine;
  final List<PomodoroTask> _tasks = [];
  String? _selectedTaskId;
  Timer? _timer;
  int _counter = 0;
  SettingsState get settings => _settings;
  PomodoroTimerState get state => _engine.state;
  List<PomodoroTask> get tasks => List.unmodifiable(_tasks);
  String? get selectedTaskId => _selectedTaskId;
  PomodoroEngine _makeEngine([PomodoroTimerState? initial]) => PomodoroEngine(
      clock: _clock,
      settings: _settings,
      initialState: initial,
      onSessionCompleted: (
          {required phase,
          required startTime,
          required endTime,
          required duration,
          required taskName}) {
        // A normally delivered tick can still arrive just after midnight.
        // Group by the original deadline, not the arrival date of the tick.
        if (phase == PomodoroPhase.work && !_interrupted(startTime)) {
          final lateBy = _clock.now().difference(endTime);
          final end = _wallClock.now().subtract(lateBy);
          _history.complete(end, duration, _selectedTaskId);
        }
        _restoredInterruption = false;
        _completionPending = true;
      });

  void _changed({bool tasksChanged = false}) {
    // Persist only the final state of an action. A multi-phase catch-up should
    // never save a new history row alongside the old, still-running deadline.
    final completed = _completionPending;
    _completionPending = false;
    if (state.isRunning) {
      _observedAt ??= _clock.now();
    } else {
      // Intentional pauses or idle time are not interruptions.
      _observedAt = null;
    }
    if (state.isInitial) {
      _gapEnd = null;
      _restoredInterruption = false;
    }
    _displayDate = today;
    _history.trim(_displayDate);
    notifyListeners();
    onChanged?.call(snapshot());
    if (tasksChanged) onTasksChanged?.call(tasks);
    if (completed) onCompleted?.call();
  }

  void _settleDeadline() {
    if (!state.isRunning) return;
    _observe();
    final end = state.targetEndTime;
    if (end != null && !end.isAfter(_clock.now())) {
      _engine.tick();
    }
  }

  void start() {
    if (state.isRunning) return;
    _engine.start();
    _changed();
  }

  void pause() {
    if (!state.isRunning) return;
    _observe();
    _engine.pause();
    _changed();
  }

  void reset() {
    _settleDeadline();
    _engine.reset();
    _changed();
  }

  void skipBreak() {
    if (!state.phase.isBreak) return;
    _settleDeadline();
    if (state.phase.isBreak && !_completionPending) _engine.skip();
    _changed();
  }

  void tick() {
    if (state.isRunning) {
      _observe();
      _engine.tick();
      _changed();
    } else if (today != _displayDate) {
      _displayDate = today;
      _history.trim(_displayDate);
      notifyListeners();
    }
  }

  bool get canStartTask => state.isInitial && state.phase == PomodoroPhase.work;

  void _activateTask(PomodoroTask task) {
    _selectedTaskId = task.id;
    _engine.setTaskName(task.title);
    _engine.start();
  }

  /// Start only an idle work phase; never interrupt or replace a live session.
  void startTask(String id) {
    if (!canStartTask) return;
    for (final task in _tasks) {
      if (task.id != id || task.completed) continue;
      _activateTask(task);
      _changed();
      return;
    }
  }

  void configure(SettingsState value, {int? dailyGoal, bool? recordsFocus}) {
    if (value.workDurationMinutes < 1 ||
        value.workDurationMinutes > 1440 ||
        value.shortBreakDurationMinutes < 1 ||
        value.shortBreakDurationMinutes > 1440 ||
        value.longBreakDurationMinutes < 1 ||
        value.longBreakDurationMinutes > 1440 ||
        value.sessionsBeforeLongBreak < 1 ||
        value.sessionsBeforeLongBreak > 20) throw ArgumentError('时长或周期无效');
    if (dailyGoal != null &&
        (dailyGoal < 1 || dailyGoal > PomodoroHistory.maxGoal)) {
      throw ArgumentError('每日目标无效');
    }
    _settleDeadline();
    _history.setPreferences(
        goal: dailyGoal ?? _history.goal,
        enabled: recordsFocus ?? _history.enabled);
    _settings = value;
    final normalized = _engine.state.copyWith(
      completedPomodorosInCycle: _engine.state.completedPomodorosInCycle %
          value.sessionsBeforeLongBreak,
    );
    _engine = _makeEngine(normalized);
    _engine.updateSettings(value);
    _changed();
  }

  void addTask(String title, {bool andStart = false}) {
    final clean = title.trim();
    if (clean.isEmpty || (andStart && !canStartTask)) return;
    final created = _wallClock.now();
    String id;
    do {
      id = '${created.microsecondsSinceEpoch}-${_counter++}';
    } while (_tasks.any((t) => t.id == id) || _history.referencesTask(id));
    _tasks.add(PomodoroTask(
        id: id, title: clean, completed: false, createdAt: created));
    // Create + start is a single action, including the persisted snapshot.
    if (andStart) _activateTask(_tasks.last);
    _changed(tasksChanged: true);
  }

  void renameTask(String id, String title) {
    final clean = title.trim();
    if (clean.isEmpty) return;
    final i = _tasks.indexWhere((t) => t.id == id);
    if (i < 0 || _tasks[i].title == clean) return;
    final t = _tasks[i];
    _tasks[i] = PomodoroTask(
        id: t.id, title: clean, completed: t.completed, createdAt: t.createdAt);
    if (_selectedTaskId == id) _engine.setTaskName(clean);
    _changed(tasksChanged: true);
  }

  void setTaskCompleted(String id, bool done) {
    final i = _tasks.indexWhere((t) => t.id == id);
    if (i < 0 || _tasks[i].completed == done) return;
    final t = _tasks[i];
    _tasks[i] = PomodoroTask(
        id: t.id, title: t.title, completed: done, createdAt: t.createdAt);
    _changed(tasksChanged: true);
  }

  void deleteTask(String id) {
    final index = _tasks.indexWhere((task) => task.id == id);
    if (index < 0) return;
    _settleDeadline();
    _tasks.removeAt(index);
    if (_selectedTaskId == id) {
      _selectedTaskId = null;
      _engine.setTaskName('');
    }
    _changed(tasksChanged: true);
  }

  void selectTask(String? id) {
    _settleDeadline();
    final match = _tasks.where((t) => t.id == id).toList();
    _selectedTaskId = match.isEmpty ? null : id;
    _engine.setTaskName(match.isEmpty ? '' : match.first.title);
    _changed();
  }

  /// 用 Hive 中已迁移的任务替换内存任务列表，并校正选中状态。
  /// 与 restore() 不同：这里任务来自上游 Hive 持久化，而非旧 JSON。
  void replaceTasksFromHive(List<PomodoroTask> tasks, {String? selectedId}) {
    final ids = <String>{};
    for (final t in tasks) {
      if (t.id.isEmpty || t.title.trim().isEmpty || !ids.add(t.id)) return;
    }
    _tasks
      ..clear()
      ..addAll(tasks);
    final selected =
        selectedId != null && ids.contains(selectedId) ? selectedId : null;
    _selectedTaskId = selected;
    final title =
        selected == null ? '' : tasks.firstWhere((t) => t.id == selected).title;
    _engine.setTaskName(title);
    notifyListeners();
  }

  Map<String, Object?> snapshot() => {
        'settings': {
          'work': _settings.workDurationMinutes,
          'short': _settings.shortBreakDurationMinutes,
          'long': _settings.longBreakDurationMinutes,
          'interval': _settings.sessionsBeforeLongBreak,
          'autoBreak': _settings.autoStartBreaks,
          'autoWork': _settings.autoStartPomodoros
        },
        'state': encodePomodoroState(state),
        'focusHistoryV1': {
          ..._history.encode(),
          // Process-local monotonic timestamps cannot survive a restart.
          if (interruptedWork) 'interrupted': true,
        },
        'tasks': [
          for (final t in _tasks)
            {
              'id': t.id,
              'title': t.title,
              'completed': t.completed,
              'createdAt': t.createdAt.toIso8601String()
            }
        ],
        'selected': _selectedTaskId,
      };
  void restore(Map<String, dynamic> data) {
    try {
      final cfg = data['settings'] as Map;
      final s = data['state'] as Map;
      final rows = data['tasks'] as List;
      final work = cfg['work'] as int,
          short = cfg['short'] as int,
          long = cfg['long'] as int,
          interval = cfg['interval'] as int;
      final autoBreak = cfg['autoBreak'] as bool,
          autoWork = cfg['autoWork'] as bool;
      if ([work, short, long].any((n) => n < 1 || n > 1440) ||
          interval < 1 ||
          interval > 20) return;
      final restoredState = decodePomodoroState(s, interval: interval);
      if (restoredState == null) return;
      final tasks = <PomodoroTask>[], ids = <String>{};
      for (final row in rows) {
        final m = row as Map;
        final id = m['id'] as String,
            title = m['title'] as String,
            done = m['completed'] as bool;
        final created = DateTime.parse(m['createdAt'] as String);
        if (id.isEmpty || title.trim().isEmpty || !ids.add(id)) return;
        tasks.add(PomodoroTask(
            id: id, title: title, completed: done, createdAt: created));
      }
      final selected = data['selected'];
      if (selected != null &&
          (selected is! String || !ids.contains(selected))) {
        return;
      }
      final selectedTitle = selected == null
          ? ''
          : tasks.firstWhere((t) => t.id == selected).title;
      final rawHistory = data['focusHistoryV1'];
      final history = PomodoroHistory.decode(rawHistory,
          totalCompleted: restoredState.totalCompletedPomodoros, today: today);
      _observedAt = null;
      _gapEnd = null;
      _restoredInterruption = restoredState.isPaused &&
          restoredState.phase == PomodoroPhase.work &&
          rawHistory is Map &&
          rawHistory['interrupted'] == true;
      _history = history;
      _displayDate = today;
      _completionPending = false;
      _settings = SettingsState(
          workDurationMinutes: work,
          shortBreakDurationMinutes: short,
          longBreakDurationMinutes: long,
          sessionsBeforeLongBreak: interval,
          autoStartBreaks: autoBreak,
          autoStartPomodoros: autoWork);
      _tasks
        ..clear()
        ..addAll(tasks);
      _selectedTaskId = selected as String?;
      _engine =
          _makeEngine(restoredState.copyWith(currentTaskName: selectedTitle));
      notifyListeners();
    } catch (_) {
      return;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_clock is _MonotonicClock) _clock.dispose();
    super.dispose();
  }
}
