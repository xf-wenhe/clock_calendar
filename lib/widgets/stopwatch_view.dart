import 'dart:async';
import 'dart:ui' show FontFeature, FontVariation;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/clipboard_writer.dart';
import '../theme/glass_theme.dart';
import '../timing/stopwatch_controller.dart';
import '../timing/stopwatch_core.dart';

class StopwatchView extends StatefulWidget {
  const StopwatchView({super.key, required this.controller});

  final StopwatchController controller;

  @override
  State<StopwatchView> createState() => _StopwatchViewState();
}

const _body = [FontVariation('wght', 455)];
const _title = [FontVariation('wght', 560)];

String _format(int ms, {bool precise = false}) {
  String two(int value) => value.toString().padLeft(2, '0');
  final hours = two(ms ~/ 3600000);
  final minutes = two(ms ~/ 60000 % 60);
  final seconds = two(ms ~/ 1000 % 60);
  final fraction =
      precise ? (ms % 1000).toString().padLeft(3, '0') : two(ms ~/ 10 % 100);
  return '$hours:$minutes:$seconds.$fraction';
}

// The view is newest-first, but a spreadsheet should be chronological.
// Preserve the original milliseconds so column sums match the exact total.
String _lapTable(List<int> totals) {
  final text = StringBuffer('圈次\t单圈\t累计');
  int previous = 0;
  for (int i = 0; i < totals.length; i++) {
    final total = totals[i];
    final lap = _format(total - previous, precise: true);
    text.write('\r\n${i + 1}\t$lap\t${_format(total, precise: true)}');
    previous = total;
  }
  return text.toString();
}

class _StopwatchViewState extends State<StopwatchView> {
  // Only the counter depends on the 50 ms samples. Controller changes update
  // the buttons and visible rows, never recompute an entire list on a tick.
  final _elapsed = ValueNotifier<int>(0);
  Timer? _ticker;
  Timer? _feedbackTimer;
  bool _active = false;
  bool _copying = false;
  bool _failed = false;
  String? _feedback;
  List<int>? _reportedLaps;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.of(context);
    if (active != _active) {
      _active = active;
      if (!_active) _clearFeedback();
      _syncTicker();
    }
  }

  void _onChanged() {
    if (!identical(widget.controller.state.laps, _reportedLaps)) {
      _clearFeedback();
    }
    _syncTicker();
    if (mounted && _active) setState(() {});
  }

  void _syncTicker() {
    if (_active) _elapsed.value = widget.controller.elapsedMs;
    if (_active && widget.controller.state.status == StopwatchStatus.running) {
      _ticker ??= Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (mounted && _active) _elapsed.value = widget.controller.elapsedMs;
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
      _clearFeedback();
      _syncTicker();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _feedbackTimer?.cancel();
    widget.controller.removeListener(_onChanged);
    _elapsed.dispose();
    super.dispose();
  }

  void _clearFeedback() {
    _feedbackTimer?.cancel();
    _reportedLaps = null;
    _feedback = null;
    _failed = false;
  }

  Future<void> _copyLaps() async {
    // StopwatchState replaces its immutable list for each lap or reset.
    // Never read the clipboard, copy automatically, or attribute an old
    // asynchronous result to a different run.
    final source = widget.controller;
    final laps = source.state.laps;
    if (!_active || _copying || laps.isEmpty) return;
    _clearFeedback();
    setState(() => _copying = true);
    bool failed = false;
    try {
      await writeClipboardText(_lapTable(laps));
    } on PlatformException {
      failed = true;
    } on MissingPluginException {
      failed = true;
    }
    if (!mounted) return;
    setState(() => _copying = false);
    if (!_active ||
        source != widget.controller ||
        !identical(source.state.laps, laps)) return;
    _reportedLaps = laps;
    _failed = failed;
    _feedback = failed ? '复制失败，请重试' : '已复制 ${laps.length} 圈';
    _feedbackTimer = Timer(Duration(seconds: failed ? 5 : 3), () {
      if (mounted) setState(_clearFeedback);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final running = c.state.status == StopwatchStatus.running;
    final idle = c.state.status == StopwatchStatus.idle;
    final laps = c.state.laps;
    return Material(
        type: MaterialType.transparency,
        child: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: LayoutBuilder(builder: (context, box) {
                  final compact = box.maxHeight < 460 || box.maxWidth < 420;
                  final shallow = box.maxHeight < 325;
                  final gap = shallow ? 4.0 : (compact ? 8.0 : 15.0);
                  return Padding(
                      padding: EdgeInsets.symmetric(
                          horizontal: (box.maxWidth * .045).clamp(8.0, 24.0),
                          vertical: compact ? 8 : 16),
                      child: Column(children: [
                        if (!shallow)
                          SizedBox(
                              height: compact ? 28 : 34,
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                            !running && !idle
                                                ? Icons
                                                    .pause_circle_outline_rounded
                                                : Icons.timer_outlined,
                                            size: 18,
                                            color: running
                                                ? GlassPalette.accentDeep
                                                : GlassPalette.mutedInk),
                                        const SizedBox(width: 7),
                                        Text(
                                            running
                                                ? '秒表运行中'
                                                : (idle ? '秒表' : '秒表已暂停'),
                                            style: const TextStyle(
                                                fontFamily:
                                                    GlassTheme.bodyFontFamily,
                                                fontVariations: _title,
                                                fontSize: 15,
                                                color: GlassPalette.ink)),
                                      ]))),
                        SizedBox(height: gap),
                        SizedBox(
                            height: shallow ? 42 : (compact ? 60 : 84),
                            child: RepaintBoundary(
                                child: ValueListenableBuilder<int>(
                              valueListenable: _elapsed,
                              builder: (context, value, _) => _Readout(value),
                            ))),
                        SizedBox(height: gap),
                        SizedBox(
                            height: 44,
                            child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 385),
                                child: _controls(c, running, idle))),
                        SizedBox(height: gap),
                        if (!shallow) ...[
                          const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '切换视图时继续计时  ·  完全退出后清零',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontFamily: GlassTheme.bodyFontFamily,
                                    fontVariations: _body,
                                    fontSize: 12,
                                    height: 1.3,
                                    color: GlassPalette.mutedInk),
                              )),
                          SizedBox(height: gap),
                        ],
                        const Divider(
                            height: 1,
                            thickness: 1,
                            color: GlassPalette.edgeSoft),
                        if (laps.isNotEmpty) ...[
                          _copyBar(laps.length),
                          Expanded(child: _LapRecords(laps)),
                        ] else
                          Expanded(
                              child: Center(
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                          idle
                                              ? '开始后，按「计圈」记录每一段用时'
                                              : '按「计圈」记录这一段用时',
                                          style: const TextStyle(
                                              fontFamily:
                                                  GlassTheme.bodyFontFamily,
                                              fontVariations: _body,
                                              fontSize: 13,
                                              color: GlassPalette.mutedInk))))),
                      ]));
                }))));
  }

  Widget _controls(StopwatchController c, bool running, bool idle) {
    const style = TextStyle(
        fontFamily: GlassTheme.bodyFontFamily,
        fontVariations: _title,
        fontSize: 14);
    final outline = OutlinedButton.styleFrom(
        textStyle: style,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap);
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
          child: FilledButton(
              style: FilledButton.styleFrom(
                  textStyle: style,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              onPressed: running ? c.pause : c.start,
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(running ? '暂停' : (idle ? '开始' : '继续'))))),
      const SizedBox(width: 8),
      Expanded(
          child: OutlinedButton(
              style: outline,
              onPressed: idle ? null : c.lap,
              child:
                  const FittedBox(fit: BoxFit.scaleDown, child: Text('计圈')))),
      const SizedBox(width: 8),
      Expanded(
          child: OutlinedButton(
              style: outline,
              onPressed: idle ? null : c.reset,
              child:
                  const FittedBox(fit: BoxFit.scaleDown, child: Text('重置')))),
    ]);
  }

  Widget _copyBar(int count) {
    return SizedBox(
        height: 48,
        child: Row(children: [
          Expanded(
              flex: 9,
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: Semantics(
                      liveRegion: true,
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                              _feedback ?? (_copying ? '正在复制…' : '已计 $count 圈'),
                              style: TextStyle(
                                  fontFamily: GlassTheme.bodyFontFamily,
                                  fontVariations: _title,
                                  fontSize: 13,
                                  color: _failed
                                      ? Theme.of(context).colorScheme.error
                                      : GlassPalette.ink)))))),
          const SizedBox(width: 8),
          Expanded(
              flex: 11,
              child: Align(
                  alignment: Alignment.centerRight,
                  child: Tooltip(
                      message: '按圈次顺序复制，可粘贴到表格（精确至毫秒）',
                      child: TextButton(
                          onPressed: _copying ? null : _copyLaps,
                          style: TextButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(0, 38),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                          child: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.content_copy_rounded, size: 16),
                                    SizedBox(width: 6),
                                    Text('复制圈记录',
                                        style: TextStyle(
                                            fontFamily:
                                                GlassTheme.bodyFontFamily,
                                            fontVariations: _title,
                                            fontSize: 13)),
                                  ])))))),
        ]));
  }
}

class _Readout extends StatelessWidget {
  const _Readout(this.elapsed);
  final int elapsed;
  @override
  Widget build(BuildContext context) {
    final parts = _format(elapsed).split('.');
    return FittedBox(
        fit: BoxFit.scaleDown,
        child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '${parts[0]}.'),
              TextSpan(
                  text: parts[1],
                  style: const TextStyle(
                      color: GlassPalette.accentDeep,
                      fontSize: 32,
                      fontWeight: FontWeight.w600)),
            ]),
            style: const TextStyle(
                fontFamily: GlassTheme.clockFontFamily,
                fontSize: 58,
                color: GlassPalette.ink,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
                height: 1.15,
                letterSpacing: -.8)));
  }
}

class _LapRecords extends StatelessWidget {
  const _LapRecords(this.totals);
  final List<int> totals;
  @override
  Widget build(BuildContext context) {
    final textSize = MediaQuery.textScalerOf(context).scale(14);
    return LayoutBuilder(builder: (context, box) {
      final stacked = box.maxWidth < textSize * 30;
      return ListView.builder(
          primary: false,
          padding: EdgeInsets.zero,
          itemCount: totals.length,
          itemBuilder: (context, index) {
            final i = totals.length - index - 1;
            final lap = totals[i] - (i == 0 ? 0 : totals[i - 1]);
            Widget time(String text, Color color) => FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(text,
                    style: TextStyle(
                        fontFamily: GlassTheme.clockFontFamily,
                        fontFamilyFallback: const [GlassTheme.bodyFontFamily],
                        fontFeatures: const [FontFeature.tabularFigures()],
                        fontSize: 14,
                        fontVariations: _body,
                        color: color)));
            final single = time('单圈 ${_format(lap)}', GlassPalette.ink);
            final total =
                time('累计 ${_format(totals[i])}', GlassPalette.mutedInk);
            return MergeSemantics(
                child: Container(
                    decoration: const BoxDecoration(
                        border: Border(
                            bottom: BorderSide(color: Color(0x336F94B5)))),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
                    child: Row(children: [
                      Expanded(
                          flex: 3,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text('第 ${i + 1} 圈',
                                  style: const TextStyle(
                                      fontFamily: GlassTheme.bodyFontFamily,
                                      fontSize: 13,
                                      fontVariations: _title,
                                      color: GlassPalette.accentDeep)))),
                      const SizedBox(width: 8),
                      if (stacked)
                        Expanded(
                            flex: 8,
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  single,
                                  const SizedBox(height: 3),
                                  total
                                ]))
                      else ...[
                        Expanded(flex: 6, child: single),
                        const SizedBox(width: 8),
                        Expanded(flex: 6, child: total)
                      ],
                    ])));
          });
    });
  }
}
