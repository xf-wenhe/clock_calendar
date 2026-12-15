import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../theme/glass_theme.dart';
import '../timing/countdown_controller.dart';
import '../timing/countdown_core.dart';
import '../timing/stopwatch_controller.dart';
import '../timing/stopwatch_core.dart';
import '../pomodoro/pomodoro_controller.dart';
import '../pomodoro/pomodoro_phase.dart';

class TimerCapsule extends StatefulWidget {
  const TimerCapsule(
      {super.key,
      required this.countdown,
      required this.onExpand,
      this.pomodoro,
      this.preferPomodoro = false,
      this.stopwatch,
      this.preferStopwatch = false,
      this.controlsEnabled = true,
      this.nativeBackdrop = false});
  final CountdownController countdown;
  final PomodoroController? pomodoro;
  final bool preferPomodoro;
  final StopwatchController? stopwatch;
  final bool preferStopwatch;
  final bool nativeBackdrop;
  final bool controlsEnabled;
  final VoidCallback onExpand;

  // A missing optional controller always falls back to the existing modes.
  ChangeNotifier get _active {
    if (preferStopwatch && stopwatch != null) return stopwatch!;
    if (preferPomodoro && pomodoro != null) return pomodoro!;
    return countdown;
  }

  @override
  State<TimerCapsule> createState() => _TimerCapsuleState();
}

class _TimerCapsuleState extends State<TimerCapsule> {
  Timer? _timer;
  bool _tickerModeEnabled = false;

  int? _refreshMs;

  bool get _running => switch (widget._active) {
        StopwatchController c => c.state.status == StopwatchStatus.running,
        PomodoroController c => c.state.isRunning,
        _ => widget.countdown.state.status == CountdownStatus.running,
      };

  @override
  void initState() {
    super.initState();
    widget._active.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerModeEnabled = TickerMode.of(context);
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant TimerCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget._active, widget._active)) {
      oldWidget._active.removeListener(_changed);
      widget._active.addListener(_changed);
    }
    _syncTimer();
  }

  void _changed() {
    _syncTimer();
    if (mounted && _tickerModeEnabled) setState(() {});
  }

  void _syncTimer() {
    final target = !_tickerModeEnabled || !_running
        ? null
        : widget._active is StopwatchController
            ? 50
            : 250;
    if (target == _refreshMs) return;
    _timer?.cancel();
    _refreshMs = target;
    _timer = target == null
        ? null
        : Timer.periodic(Duration(milliseconds: target), (_) {
            if (mounted && _tickerModeEnabled) setState(() {});
          });
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget._active.removeListener(_changed);
    super.dispose();
  }

  String _elapsed(int ms) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(ms ~/ 3600000)}:${two((ms ~/ 60000) % 60)}:${two((ms ~/ 1000) % 60)}.${two((ms ~/ 10) % 100)}';
  }

  String _format(int ms) {
    final n = (ms + 999) ~/ 1000;
    final h = n ~/ 3600, m = (n ~/ 60) % 60, s = n % 60;
    return h > 0
        ? '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
        : '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final active = widget._active;
    final watch = active is StopwatchController ? active : null;
    final p = active is PomodoroController ? active : null;
    final running = _running;
    final idle = watch?.state.status == StopwatchStatus.idle;
    final title = watch != null
        ? '秒表'
        : p != null
            ? (p.state.phase == PomodoroPhase.work
                ? '专注'
                : p.state.phase == PomodoroPhase.shortBreak
                    ? '短休息'
                    : '长休息')
            : '倒计时';
    final value = watch != null
        ? _elapsed(watch.elapsedMs)
        : p?.state.formattedTime ?? _format(widget.countdown.remainingMs);
    final caption = Text(title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: GlassPalette.mutedInk,
          fontSize: 12,
        ));
    void toggle() {
      if (watch != null) {
        if (running) {
          watch.pause();
        } else {
          watch.start();
        }
      } else if (p != null) {
        if (running) {
          p.pause();
        } else {
          p.start();
        }
      } else {
        if (running) {
          widget.countdown.pause();
        } else if (widget.countdown.state.status == CountdownStatus.paused) {
          widget.countdown.resume();
        } else {
          widget.countdown.start();
        }
      }
    }

    return Material(
        color: widget.nativeBackdrop
            ? GlassPalette.glassCanvas
            : GlassPalette.fallback,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: GlassPalette.edgeSoft),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              Expanded(
                  child: DragToMoveArea(
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                    Flexible(
                      flex: 2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: watch == null || watch.state.laps.isEmpty
                            ? caption
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  caption,
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                        ' · 已计 ${watch.state.laps.length} 圈',
                                        style: const TextStyle(
                                            color: GlassPalette.accentDeep,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600)),
                                  ),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Flexible(
                      flex: 5,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(value,
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                                color: GlassPalette.ink,
                                fontSize: 25,
                                fontFamily: GlassTheme.clockFontFamily,
                                fontFeatures: [FontFeature.tabularFigures()],
                                fontWeight: FontWeight.w700)),
                      ),
                    ),
                    if (watch == null) ...[
                      const SizedBox(height: 7),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: p?.state.progress ??
                              widget.countdown.state.progress(
                                  widget.countdown.state.endsAt == null
                                      ? 0
                                      : widget.countdown.state.endsAt! -
                                          widget.countdown.remainingMs),
                          minHeight: 3,
                          color: GlassPalette.accentDeep,
                          backgroundColor: GlassPalette.today,
                        ),
                      ),
                    ],
                  ]))),
              const SizedBox(width: 10),
              IconButton(
                  tooltip: running
                      ? '暂停'
                      : idle
                          ? '开始'
                          : '继续',
                  onPressed: widget.controlsEnabled ? toggle : null,
                  color: GlassPalette.accentDeep,
                  icon: Icon(running
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded)),
              if (watch != null)
                IconButton(
                  tooltip: '计圈',
                  onPressed: widget.controlsEnabled && !idle ? watch.lap : null,
                  color: GlassPalette.accentDeep,
                  icon: const Icon(Icons.flag_outlined),
                ),
              IconButton(
                  tooltip: '展开',
                  onPressed: widget.onExpand,
                  color: GlassPalette.ink,
                  icon: const Icon(Icons.north_east_rounded)),
            ])));
  }
}
