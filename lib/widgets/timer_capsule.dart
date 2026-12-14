import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../theme/glass_theme.dart';
import '../timing/countdown_controller.dart';
import '../timing/countdown_core.dart';
import '../pomodoro/pomodoro_controller.dart';
import '../pomodoro/pomodoro_phase.dart';

class TimerCapsule extends StatefulWidget {
  const TimerCapsule(
      {super.key,
      required this.countdown,
      required this.onExpand,
      this.pomodoro,
      this.preferPomodoro = false,
      this.nativeBackdrop = false});
  final CountdownController countdown;
  final PomodoroController? pomodoro;
  final bool preferPomodoro;
  final bool nativeBackdrop;
  final VoidCallback onExpand;
  @override
  State<TimerCapsule> createState() => _TimerCapsuleState();
}

class _TimerCapsuleState extends State<TimerCapsule> {
  Timer? _timer;
  bool _tickerModeEnabled = false;

  bool get _usePomodoro => widget.preferPomodoro && widget.pomodoro != null;

  bool get _running => _usePomodoro
      ? widget.pomodoro!.state.isRunning
      : widget.countdown.state.status == CountdownStatus.running;

  @override
  void initState() {
    super.initState();
    widget.countdown.addListener(_changed);
    widget.pomodoro?.addListener(_changed);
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
    if (oldWidget.countdown != widget.countdown) {
      oldWidget.countdown.removeListener(_changed);
      widget.countdown.addListener(_changed);
    }
    if (oldWidget.pomodoro != widget.pomodoro) {
      oldWidget.pomodoro?.removeListener(_changed);
      widget.pomodoro?.addListener(_changed);
    }
    _syncTimer();
  }

  void _changed() {
    _syncTimer();
    if (mounted && _tickerModeEnabled) setState(() {});
  }

  void _syncTimer() {
    if (_tickerModeEnabled && _running) {
      _timer ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (mounted && _tickerModeEnabled) setState(() {});
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.countdown.removeListener(_changed);
    widget.pomodoro?.removeListener(_changed);
    super.dispose();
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
    final p = widget.pomodoro, usePomo = _usePomodoro;
    final running = _running;
    final title = usePomo
        ? (p!.state.phase == PomodoroPhase.work
            ? '专注'
            : p.state.phase == PomodoroPhase.shortBreak
                ? '短休息'
                : '长休息')
        : '倒计时';
    final value = usePomo
        ? p!.state.formattedTime
        : _format(widget.countdown.remainingMs);
    final progress = usePomo
        ? p!.state.progress
        : widget.countdown.state.progress(widget.countdown.state.endsAt == null
            ? 0
            : widget.countdown.state.endsAt! - widget.countdown.remainingMs);
    void toggle() {
      if (usePomo) {
        if (running) {
          p!.pause();
        } else {
          p!.start();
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
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: GlassPalette.mutedInk,
                          fontSize: 12,
                        )),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(value,
                          style: const TextStyle(
                              color: GlassPalette.ink,
                              fontSize: 25,
                              fontFamily: GlassTheme.clockFontFamily,
                              fontFeatures: [FontFeature.tabularFigures()],
                              fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(height: 7),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        color: GlassPalette.accentDeep,
                        backgroundColor: GlassPalette.today,
                      ),
                    ),
                  ]))),
              const SizedBox(width: 10),
              IconButton(
                  tooltip: running ? '暂停' : '继续',
                  onPressed: toggle,
                  color: GlassPalette.accentDeep,
                  icon: Icon(running
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded)),
              IconButton(
                  tooltip: '展开',
                  onPressed: widget.onExpand,
                  color: GlassPalette.ink,
                  icon: const Icon(Icons.arrow_outward_rounded)),
            ])));
  }
}
