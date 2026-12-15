import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, FontVariation;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/glass_theme.dart';
import '../utils/time_format.dart';
import 'clock_dial_painter.dart';

class ClockWidget extends StatefulWidget {
  const ClockWidget({
    super.key,
    this.showTimeChip = true,
    this.showDateChip = true,
    this.use24Hour = true,
    this.showSeconds = true,
    this.smoothSeconds = true,
    this.now,
  });

  final bool showTimeChip;
  final bool showDateChip;
  final bool use24Hour;
  final bool showSeconds;

  /// Keep the second hand visible but move it in whole-second steps when
  /// disabled. A system request to reduce motion always takes precedence.
  final bool smoothSeconds;
  final DateTime Function()? now;

  @override
  State<ClockWidget> createState() => _ClockWidgetState();
}

class _ClockWidgetState extends State<ClockWidget>
    with SingleTickerProviderStateMixin {
  DateTime _now = DateTime.now();
  late final ValueNotifier<DateTime> _handsTime = ValueNotifier(_now);
  Ticker? _handsTicker;
  Timer? _textTimer;
  bool _tickerModeEnabled = true;
  bool _resolvedTickerMode = false;
  bool _animationsEnabled = true;

  bool get _sweeping =>
      widget.showSeconds && widget.smoothSeconds && _animationsEnabled;

  DateTime _readNow() => widget.now?.call() ?? DateTime.now();

  void _updateHands(DateTime now) {
    _handsTime.value = _sweeping
        ? now
        : now.subtract(Duration(
            milliseconds: now.millisecond, microseconds: now.microsecond));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerModeEnabled = TickerMode.of(context);
    final animationsEnabled =
        !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);
    if (!_resolvedTickerMode ||
        tickerModeEnabled != _tickerModeEnabled ||
        animationsEnabled != _animationsEnabled) {
      _resolvedTickerMode = true;
      _tickerModeEnabled = tickerModeEnabled;
      _animationsEnabled = animationsEnabled;
      _syncActivity();
    }
  }

  @override
  void didUpdateWidget(covariant ClockWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showSeconds != widget.showSeconds ||
        (widget.showSeconds &&
            oldWidget.smoothSeconds != widget.smoothSeconds) ||
        oldWidget.showTimeChip != widget.showTimeChip ||
        oldWidget.showDateChip != widget.showDateChip ||
        oldWidget.now != widget.now) {
      _syncActivity();
    }
  }

  @override
  void dispose() {
    _textTimer?.cancel();
    _handsTicker?.dispose();
    _handsTime.dispose();
    super.dispose();
  }

  void _syncActivity() {
    _textTimer?.cancel();
    _textTimer = null;
    if (!_tickerModeEnabled) {
      _handsTicker?.stop();
      return;
    }

    final now = _readNow();
    _now = now;
    _updateHands(now);
    if (_sweeping) {
      final ticker = _handsTicker ??= createTicker(_tickHands);
      if (!ticker.isActive) ticker.start();
    } else {
      _handsTicker?.stop();
    }

    // A smooth dial without labels needs only its frame ticker. A stepped
    // dial (including the miniature clock) uses the boundary timer alone.
    if (widget.showTimeChip || widget.showDateChip || !_sweeping) {
      _scheduleBoundary(now);
    }
  }

  void _tickHands(Duration elapsed) => _updateHands(_readNow());

  void _scheduleBoundary(DateTime now) {
    // Schedule from the same sample that we rendered. Re-reading across
    // 59.999 -> 00.000 would skip a whole second/minute. Round the delay
    // up to a positive whole millisecond on desktop timer implementations.
    final seconds = widget.showSeconds ? 1 : 60 - now.second;
    final delay = Duration(milliseconds: seconds * 1000 - now.millisecond);
    _textTimer = Timer(delay, () {
      if (!mounted || !_tickerModeEnabled) return;
      final next = _readNow();
      _now = next;
      if (!_sweeping) _updateHands(next);
      if (widget.showTimeChip || widget.showDateChip) setState(() {});
      _scheduleBoundary(next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final constraints = LayoutBuilder(
      builder: (context, box) {
        final maxWidth = box.maxWidth.isFinite ? box.maxWidth : 520.0;
        final maxHeight = box.maxHeight.isFinite ? box.maxHeight : maxWidth;
        final hasText = widget.showTimeChip || widget.showDateChip;
        final side = math.min(
            math.min(maxWidth, maxHeight), hasText ? 710.0 : double.infinity);
        final envelope = hasText ? math.min(maxHeight, side * 1.2) : side;
        final minute = _now.hour * 60 + _now.minute;
        final showContext = widget.showDateChip && envelope >= 230;
        final outerPadding =
            math.min(side * .06, math.max(side * .035, hasText ? 8.0 : 4.0));
        final labelHeight =
            math.min(envelope * .18, (side * .119).clamp(30.0, 75.0));
        final dateHeight =
            math.min(envelope * .12, (side * .075).clamp(28.0, 40.0));
        final verticalGap =
            math.min(math.max(side * .019, 6.0), envelope * .025);
        final labelSpace = (widget.showTimeChip ? labelHeight : 0.0) +
            (widget.showDateChip ? dateHeight : 0.0) +
            (widget.showTimeChip ? verticalGap : 0) +
            (widget.showDateChip ? verticalGap : 0);
        final dialSide = math.max(
          math.min(side, envelope - labelSpace) - outerPadding * 2,
          0.0,
        );

        return SizedBox(
          width: side,
          height: envelope,
          child: Padding(
            padding: EdgeInsets.all(outerPadding),
            child: Column(
              children: [
                if (widget.showTimeChip) ...[
                  SizedBox(
                    height: labelHeight,
                    child: Center(child: _buildTimeText(side)),
                  ),
                  SizedBox(height: verticalGap),
                ],
                Expanded(
                  child: Center(
                    child: SizedBox.square(
                      dimension: dialSide,
                      child: _ClockDial(
                        minuteOfDay: hasText ? minute : null,
                        handsTime: _handsTime,
                        showSeconds: widget.showSeconds,
                        ink: GlassPalette.ink,
                        mutedInk: GlassPalette.mutedInk,
                        accent: GlassPalette.accent,
                      ),
                    ),
                  ),
                ),
                if (widget.showDateChip) ...[
                  SizedBox(height: verticalGap),
                  SizedBox(
                    height: dateHeight,
                    child: Center(child: _buildDateText(side, showContext)),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );

    return constraints;
  }

  Widget _buildTimeText(double side) {
    final fontSize = (side * .098).clamp(23.0, 64.0).toDouble();
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        formatClock(
          _now,
          use24Hour: widget.use24Hour,
          showSeconds: widget.showSeconds,
        ),
        style: TextStyle(
          fontFamily: 'Cascadia Mono',
          fontFamilyFallback: const [
            'Noto Sans SC',
            'Consolas',
            'Roboto Mono',
            'monospace'
          ],
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: GlassPalette.ink,
          letterSpacing: .55,
          height: 1.1,
        ),
      ),
    );
  }

  Widget _buildDateText(double side, bool showContext) {
    final size = (side * .033).clamp(12.0, 16.0);
    final hour = _now.hour;
    final percent = (hour * 60 + _now.minute) * 100 ~/ 1440;
    final period = switch (hour) {
      < 5 => '夜深',
      < 9 => '清晨',
      < 11 => '上午',
      < 14 => '午间',
      < 17 => '下午',
      < 19 => '傍晚',
      < 23 => '夜晚',
      _ => '深夜',
    };
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_formatDate(_now),
              style: TextStyle(
                fontFamily: 'Noto Sans SC',
                fontVariations: const [FontVariation('wght', 475)],
                fontSize: size,
                fontWeight: FontWeight.w600,
                color: GlassPalette.ink,
                height: 1.25,
              )),
          if (showContext) ...[
            Container(
                width: 1,
                height: size,
                color: GlassPalette.edgeSoft,
                margin: EdgeInsets.symmetric(horizontal: size * .85)),
            Tooltip(
              message: '表盘外环表示今天已过的时间，按本地钟表计算',
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                    hour < 6 || hour >= 19
                        ? Icons.nightlight_round
                        : Icons.wb_sunny_outlined,
                    size: size + 1,
                    color: GlassPalette.accentDeep),
                const SizedBox(width: 5),
                Text('$period  ·  今日已过 $percent%',
                    style: TextStyle(
                        fontFamily: 'Noto Sans SC',
                        fontVariations: const [FontVariation('wght', 475)],
                        fontSize: size * .9,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: GlassPalette.accentDeep)),
              ]),
            ),
          ]
        ],
      ),
    );
  }

  static String _formatDate(DateTime now) {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return '${now.month}月${now.day}日  ${weekdays[now.weekday - 1]}';
  }
}

class _ClockDial extends StatelessWidget {
  const _ClockDial({
    required this.minuteOfDay,
    required this.handsTime,
    required this.showSeconds,
    required this.ink,
    required this.mutedInk,
    required this.accent,
  });

  final int? minuteOfDay;
  final ValueListenable<DateTime> handsTime;
  final bool showSeconds;
  final Color ink;
  final Color mutedInk;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          return DecoratedBox(
            decoration: BoxDecoration(
              color: GlassPalette.fallbackRaised,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFBDD3E8), width: 1),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x14283F48),
                  blurRadius: 18,
                  spreadRadius: -8,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: ClipOval(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                      child: CustomPaint(
                    painter: ClockDialFacePainter(
                      minuteOfDay: minuteOfDay,
                      ink: ink,
                      mutedInk: mutedInk,
                      accent: accent,
                    ),
                  )),
                  CustomPaint(
                    painter: ClockDialHandsPainter(
                      time: handsTime,
                      showSeconds: showSeconds,
                      ink: ink,
                      accent: accent,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
