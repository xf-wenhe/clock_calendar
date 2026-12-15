import 'dart:async';
import 'dart:math' as math;

import '../pomodoro/pomodoro_phase.dart';
import '../timing/countdown_core.dart';
import '../timing/stopwatch_core.dart';

/// Only fixed labels and monotonic timer values can enter a public tray tip.
/// No task, alarm, calendar or other user-supplied text is accepted.
final class TrayTimerSnapshot {
  const TrayTimerSnapshot({
    this.countdown = CountdownStatus.idle,
    this.countdownMs = 0,
    this.focusRunning = false,
    this.focusPaused = false,
    this.phase = PomodoroPhase.work,
    this.focusMs = 0,
    this.stopwatch = StopwatchStatus.idle,
    this.elapsedMs = 0,
  });

  static const idleText = 'CHRONO · 时钟与日历';
  final CountdownStatus countdown;
  final StopwatchStatus stopwatch;
  final PomodoroPhase phase;
  final bool focusRunning, focusPaused;
  final int countdownMs, focusMs, elapsedMs;

  static String _time(int ms, {bool elapsed = false, bool focus = false}) {
    final safe = math.max(0, ms);
    final seconds = safe ~/ 1000 + (elapsed || safe % 1000 == 0 ? 0 : 1);
    final hours = focus ? 0 : seconds ~/ 3600;
    final minutes = focus ? seconds ~/ 60 : seconds ~/ 60 % 60;
    final face =
        '${minutes.toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
    return hours == 0 ? face : '$hours:$face';
  }

  String get text {
    final live = <String>[], paused = <String>[];
    void add(String value, bool running) {
      if (running) {
        live.add(value);
      } else {
        paused.add('$value（暂停）');
      }
    }

    if (countdown == CountdownStatus.running ||
        countdown == CountdownStatus.paused) {
      add('倒计时 ${_time(countdownMs)}', countdown == CountdownStatus.running);
    }
    if (focusRunning || focusPaused) {
      final name = switch (phase) {
        PomodoroPhase.work => '专注',
        PomodoroPhase.shortBreak => '短休息',
        PomodoroPhase.longBreak => '长休息',
      };
      add('$name ${_time(focusMs, focus: true)}', focusRunning);
    }
    if (stopwatch != StopwatchStatus.idle) {
      add('秒表 ${_time(elapsedMs, elapsed: true)}',
          stopwatch == StopwatchStatus.running);
    }
    final body = [...live, ...paused].join('；');
    return body.isEmpty ? idleText : 'CHRONO · $body';
  }

  int? get _nearestMs {
    if (countdown != CountdownStatus.running) {
      return focusRunning ? focusMs : null;
    }
    return focusRunning ? math.min(countdownMs, focusMs) : countdownMs;
  }

  // Changes that must bypass the normal refresh cadence. A paused timer has
  // no periodic wake-up, so include any restored, frozen value as well.
  Object get _state => (
        countdown,
        countdown == CountdownStatus.paused ? countdownMs : null,
        focusRunning,
        focusPaused,
        focusRunning || focusPaused ? phase : null,
        focusPaused ? focusMs : null,
        stopwatch,
        stopwatch == StopwatchStatus.paused ? elapsedMs : null,
        (_nearestMs ?? 60001) <= 60000,
      );

  int? get _intervalMs {
    final nearest = _nearestMs;
    if (nearest == null) {
      return stopwatch == StopwatchStatus.running ? 5000 : null;
    }
    // Wake early at the one-minute boundary without polling every frame.
    return nearest <= 60000 ? 1000 : (nearest - 60000).clamp(1000, 5000);
  }
}

/// Bound the cost of publishing a status even if a native call stalls.
/// Controller changes call [refresh]; an optional single timer covers the
/// gaps between changes. A failed writer disables only this status publisher.
final class TrayTimerStatus {
  TrayTimerStatus({
    required this.read,
    required this.write,
    int Function()? nowMs,
    this.autoTick = true,
  }) : _nowMs = nowMs;

  final TrayTimerSnapshot Function() read;
  final Future<void> Function(String) write;
  final bool autoTick;
  final int Function()? _nowMs;
  final _clock = Stopwatch();
  bool _ready = false, _disposed = false, _writing = false;
  int _generation = 0;
  Timer? _timer;
  int? _nextAt, _lastNow;
  Object? _state;
  String? _sent, _pending;

  bool get ready => _ready;

  void setReady(bool value, {String? initialText}) {
    if (_disposed || value == _ready) return;
    _generation++;
    _ready = value;
    _timer?.cancel();
    _timer = null;
    _nextAt = _lastNow = null;
    _state = null;
    _pending = null;
    _sent = value && !_writing ? initialText : null;
    if (value) {
      if (_nowMs == null) _clock.start();
      refresh();
    } else {
      _clock.stop();
    }
  }

  void refresh() {
    if (!_ready) return;
    final snapshot = read();
    final now = _nowMs?.call() ?? _clock.elapsedMilliseconds;
    final state = snapshot._state;
    final last = _lastNow;
    _lastNow = now;
    if (last != null && now < last && _nextAt != null) {
      // If the timebase resets, keep only the outstanding delay. Do not
      // freeze until the old epoch catches up or dispatch a burst of samples.
      _nextAt = now + math.max(0, _nextAt! - last);
      _timer?.cancel();
      _timer = null;
    }
    final due = _nextAt;
    if (_state == state && (due == null || now < due)) {
      if (due != null && _timer == null) _arm(due - now);
      return;
    }
    _state = state;
    _timer?.cancel();
    _timer = null;
    final interval = snapshot._intervalMs;
    _nextAt = interval == null ? null : now + interval;
    if (interval != null) _arm(interval);

    // Always replace the waiting value, even when it equals the last sent
    // text: a different write may still be in flight (A -> B -> A).
    _pending = snapshot.text;
    if (!_writing) unawaited(_flush());
  }

  void _arm(int ms) {
    if (!autoTick) return;
    _timer = Timer(Duration(milliseconds: ms), () {
      _timer = null;
      refresh();
    });
  }

  Future<void> _flush() async {
    _writing = true;
    try {
      while (_ready && _pending != null) {
        final next = _pending!;
        _pending = null;
        if (next == _sent) continue;
        final generation = _generation;
        try {
          await write(next);
          if (_generation == generation) _sent = next;
        } catch (_) {
          if (_generation == generation) setReady(false);
        }
      }
    } finally {
      _writing = false;
    }
  }

  void dispose() {
    setReady(false);
    _disposed = true;
  }
}
