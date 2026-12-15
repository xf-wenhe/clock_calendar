import 'dart:async';
import 'dart:ui' show FontFeature, FontVariation;

import 'package:flutter/material.dart';

import '../pomodoro/pomodoro_controller.dart';
import '../pomodoro/pomodoro_phase.dart';
import '../theme/glass_theme.dart';
import '../timing/countdown_controller.dart';
import '../timing/countdown_core.dart';
import '../timing/stopwatch_controller.dart';
import '../timing/stopwatch_core.dart';

enum ChronoActivity { countdown, focus, stopwatch }

/// Shows ongoing timers without changing pages or competing with the clock.
/// Stops polling when the full workspace is hidden or all running clocks stop.
class ChronoActivityIndicator extends StatefulWidget {
  const ChronoActivityIndicator({
    super.key,
    required this.countdown,
    required this.pomodoro,
    required this.stopwatch,
    required this.onOpen,
    this.compact = false,
  });

  final CountdownController countdown;
  final PomodoroController pomodoro;
  final StopwatchController stopwatch;
  final ValueChanged<ChronoActivity> onOpen;
  final bool compact;

  @override
  State<ChronoActivityIndicator> createState() =>
      _ChronoActivityIndicatorState();
}

typedef _Activity = ({
  ChronoActivity kind,
  String title,
  String value,
  bool running,
  int urgency,
});

class _ChronoActivityIndicatorState extends State<ChronoActivityIndicator> {
  Timer? _refresh;
  bool _visible = false;

  void _addListeners(ChronoActivityIndicator source) {
    source.countdown.addListener(_changed);
    source.pomodoro.addListener(_changed);
    source.stopwatch.addListener(_changed);
  }

  void _removeListeners(ChronoActivityIndicator source) {
    source.countdown.removeListener(_changed);
    source.pomodoro.removeListener(_changed);
    source.stopwatch.removeListener(_changed);
  }

  @override
  void initState() {
    super.initState();
    _addListeners(widget);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.of(context);
    _syncTimer();
  }

  @override
  void didUpdateWidget(ChronoActivityIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.countdown != widget.countdown ||
        oldWidget.pomodoro != widget.pomodoro ||
        oldWidget.stopwatch != widget.stopwatch) {
      _removeListeners(oldWidget);
      _addListeners(widget);
      _syncTimer();
    }
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _removeListeners(widget);
    super.dispose();
  }

  void _changed() {
    _syncTimer();
    if (_visible && mounted) setState(() {});
  }

  void _syncTimer() {
    // The focus controller publishes its own one-second updates.
    final needsRefresh = _visible &&
        (widget.countdown.state.status == CountdownStatus.running ||
            widget.stopwatch.state.status == StopwatchStatus.running);
    if (needsRefresh) {
      _refresh ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _visible) setState(() {});
      });
    } else {
      _refresh?.cancel();
      _refresh = null;
    }
  }

  static String _format(int units, {bool elapsed = false}) {
    final total = (units + (elapsed ? 0 : 999)) ~/ 1000;
    final hours = total ~/ 3600;
    final minutes = (total ~/ 60) % 60;
    final seconds = total % 60;
    final face =
        '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    return hours > 0 ? '$hours:$face' : face;
  }

  List<_Activity> _read() {
    final countdown = widget.countdown.state.status;
    final focus = widget.pomodoro.state;
    final stopwatch = widget.stopwatch.state.status;
    final activities = <_Activity>[
      if (countdown == CountdownStatus.running ||
          countdown == CountdownStatus.paused)
        (
          kind: ChronoActivity.countdown,
          title: '倒计时',
          value: _format(widget.countdown.remainingMs),
          running: countdown == CountdownStatus.running,
          urgency: widget.countdown.remainingMs
        ),
      if (!focus.isInitial)
        (
          kind: ChronoActivity.focus,
          title: switch (focus.phase) {
            PomodoroPhase.work => '专注',
            PomodoroPhase.shortBreak => '短休息',
            PomodoroPhase.longBreak => '长休息',
          },
          value: focus.formattedTime,
          running: focus.isRunning,
          urgency: focus.remainingDuration.inMilliseconds
        ),
      if (stopwatch != StopwatchStatus.idle)
        (
          kind: ChronoActivity.stopwatch,
          title: '秒表',
          value: _format(widget.stopwatch.elapsedMs, elapsed: true),
          running: stopwatch == StopwatchStatus.running,
          urgency: 1 << 40
        ),
    ];
    activities.sort((a, b) => a.running != b.running
        ? (a.running ? -1 : 1)
        : (a.urgency == b.urgency
            ? a.kind.index.compareTo(b.kind.index)
            : a.urgency.compareTo(b.urgency)));
    return activities;
  }

  IconData _symbol(_Activity item) => item.running
      ? Icons.timelapse_rounded
      : Icons.pause_circle_outline_rounded;

  String _description(_Activity item) =>
      '${item.title} ${item.value}${item.running ? '' : ' · 已暂停'}';

  bool _menuOpen = false;

  Future<void> _openMenu(
      BuildContext anchorContext, List<_Activity> activities) async {
    if (_menuOpen) return;
    if (activities.length == 1) {
      widget.onOpen(activities.single.kind);
      return;
    }
    final anchor = anchorContext.findRenderObject();
    final layer = Overlay.maybeOf(anchorContext)?.context.findRenderObject();
    if (anchor is! RenderBox || layer is! RenderBox) return;
    final bounds = Rect.fromPoints(
        anchor.localToGlobal(Offset.zero, ancestor: layer),
        anchor.localToGlobal(anchor.size.bottomRight(Offset.zero),
            ancestor: layer));
    _menuOpen = true;
    try {
      final choice = await showMenu<ChronoActivity>(
        context: anchorContext,
        position: RelativeRect.fromRect(bounds, Offset.zero & layer.size),
        items: [
          for (final activity in activities)
            PopupMenuItem(
              value: activity.kind,
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(_symbol(activity)),
                title: Text(_description(activity)),
              ),
            ),
        ],
      );
      // The route answer belongs to our stable state, not a particular button
      // that vanishes when one of the timers completes mid-menu.
      if (mounted && choice != null) widget.onOpen(choice);
    } finally {
      _menuOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final activities = _read();
    if (activities.isEmpty || !_visible) return const SizedBox.shrink();
    final top = activities.first;
    final title = activities.map(_description).join('；');
    final colors = Theme.of(context).colorScheme;
    final button = Padding(
      padding:
          EdgeInsets.symmetric(horizontal: widget.compact ? 8 : 9, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_symbol(top), size: 17, color: colors.primary),
          if (!widget.compact) ...[
            const SizedBox(width: 5),
            Text(top.value,
                style: TextStyle(
                  color: colors.primary,
                  fontFamily: GlassTheme.clockFontFamily,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  fontVariations: const [FontVariation('wght', 600)],
                  fontSize: 13,
                )),
          ],
          if (activities.length > 1) ...[
            const SizedBox(width: 3),
            Text('${activities.length}',
                style: TextStyle(color: colors.primary, fontSize: 10)),
          ],
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Material(
        type: MaterialType.transparency,
        shape: StadiumBorder(
            side: BorderSide(color: colors.primary.withOpacity(.22))),
        child: Ink(
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: colors.primary.withOpacity(.07),
          ),
          child: Tooltip(
            message: title,
            child: Builder(
              builder: (anchor) => InkWell(
                key: activities.length == 1
                    ? const Key('chrono-live-timer')
                    : const Key('chrono-live-timers'),
                borderRadius: BorderRadius.circular(24),
                onTap: () => _openMenu(anchor, activities),
                child: button,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
