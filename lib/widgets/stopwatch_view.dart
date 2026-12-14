import 'dart:async';
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import '../timing/stopwatch_controller.dart';
import '../timing/stopwatch_core.dart';
import '../theme/glass_theme.dart';

class StopwatchView extends StatefulWidget {
  const StopwatchView({super.key, required this.controller});
  final StopwatchController controller;
  @override
  State<StopwatchView> createState() => _StopwatchViewState();
}

class _StopwatchViewState extends State<StopwatchView> {
  Timer? _ticker;
  bool _tickerModeEnabled = true;
  bool _resolvedTickerMode = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    _syncTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.of(context);
    if (!_resolvedTickerMode || enabled != _tickerModeEnabled) {
      _resolvedTickerMode = true;
      _tickerModeEnabled = enabled;
      _syncTicker();
    }
  }

  void _onChanged() {
    _syncTicker();
    if (mounted && _tickerModeEnabled) setState(() {});
  }

  void _syncTicker() {
    if (_tickerModeEnabled &&
        widget.controller.state.status == StopwatchStatus.running) {
      _ticker ??= Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (mounted && _tickerModeEnabled) setState(() {});
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void didUpdateWidget(covariant StopwatchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
      _syncTicker();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  String _format(int ms) {
    final hours = ms ~/ 3600000;
    final minutes = (ms ~/ 60000) % 60;
    final seconds = (ms ~/ 1000) % 60;
    final hundredths = (ms ~/ 10) % 100;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}.${hundredths.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final running = c.state.status == StopwatchStatus.running;
    final idle = c.state.status == StopwatchStatus.idle;
    final durations = c.state.lapDurations;
    final parts = _format(c.elapsedMs).split('.');
    final colors = Theme.of(context).colorScheme;
    return Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
              child: Column(children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: running
                            ? GlassPalette.accent
                            : GlassPalette.mutedInk,
                        boxShadow: running
                            ? [
                                BoxShadow(
                                  color: GlassPalette.accent.withAlpha(100),
                                  blurRadius: 10,
                                ),
                              ]
                            : null,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      running ? '秒表运行中' : '秒表',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                FittedBox(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${parts[0]}.',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextSpan(
                          text: parts[1],
                          style: const TextStyle(
                            color: GlassPalette.accentDeep,
                            fontSize: 30,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    style: const TextStyle(
                      fontFamily: 'Cascadia Mono',
                      fontSize: 58,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                      letterSpacing: -0.8,
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                          onPressed: running ? c.pause : c.start,
                          child: Text(running
                              ? '暂停'
                              : idle
                                  ? '开始'
                                  : '继续')),
                      OutlinedButton(
                          onPressed: idle ? null : c.lap,
                          child: const Text('计圈')),
                      OutlinedButton(
                          onPressed: idle ? null : c.reset,
                          child: const Text('重置')),
                    ]),
                const SizedBox(height: 16),
                const Text(
                  '切换视图时继续计时  ·  完全退出后清零',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: GlassPalette.mutedInk,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                    child: ListView.builder(
                        itemCount: c.state.laps.length,
                        itemBuilder: (context, index) {
                          final i = c.state.laps.length - index - 1;
                          return ListTile(
                              dense: true,
                              title: Text('第 ${i + 1} 圈'),
                              subtitle: Text('单圈 ${_format(durations[i])}'),
                              trailing: Text('累计 ${_format(c.state.laps[i])}'));
                        })),
              ]),
            )));
  }
}
