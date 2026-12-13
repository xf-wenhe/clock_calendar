import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'dart:ui' show FontFeature;

import '../utils/time_format.dart';
import 'clock_dial_painter.dart';

class ClockWidget extends StatefulWidget {
  const ClockWidget({
    super.key,
    this.showTimeChip = true,
    this.showDateChip = true,
    this.use24Hour = true,
    this.showSeconds = true,
    this.now,
  });

  final bool showTimeChip;
  final bool showDateChip;
  final bool use24Hour;
  final bool showSeconds;
  final DateTime Function()? now;

  @override
  State<ClockWidget> createState() => _ClockWidgetState();
}

class _ClockWidgetState extends State<ClockWidget>
    with SingleTickerProviderStateMixin {
  DateTime _now = DateTime.now();
  late final ValueNotifier<DateTime> _handsTime = ValueNotifier(_now);
  late final Ticker _handsTicker = createTicker(_tickHands);
  Timer? _textTimer;
  bool _tickerModeEnabled = true;
  bool _resolvedTickerMode = false;
  bool _animationsEnabled = true;

  bool get _needsTextTick =>
      widget.showTimeChip ||
      widget.showDateChip ||
      !widget.showSeconds ||
      !_animationsEnabled;

  DateTime _readNow() => widget.now?.call() ?? DateTime.now();

  void _updateHands(DateTime now) {
    _handsTime.value = _animationsEnabled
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
        oldWidget.showTimeChip != widget.showTimeChip ||
        oldWidget.showDateChip != widget.showDateChip ||
        oldWidget.now != widget.now) {
      _syncActivity();
    }
  }

  @override
  void dispose() {
    _textTimer?.cancel();
    _handsTicker.dispose();
    _handsTime.dispose();
    super.dispose();
  }

  void _syncActivity() {
    _textTimer?.cancel();
    _textTimer = null;
    final now = _readNow();
    _now = now;
    _updateHands(now);

    if (!_tickerModeEnabled) {
      if (_handsTicker.isActive) _handsTicker.stop();
      return;
    }

    if (widget.showSeconds && _animationsEnabled) {
      if (!_handsTicker.isActive) _handsTicker.start();
    } else if (_handsTicker.isActive) {
      _handsTicker.stop();
    }

    if (_needsTextTick) _scheduleTextTick();
  }

  void _tickHands(Duration elapsed) {
    _updateHands(_readNow());
  }

  void _scheduleTextTick() {
    if (!_tickerModeEnabled || !_needsTextTick) return;

    final now = _readNow();
    final untilNextSecond = Duration(
      milliseconds: 1000 - now.millisecond,
      microseconds: -now.microsecond,
    );
    final delay = widget.showSeconds
        ? untilNextSecond
        : const Duration(minutes: 1) -
            Duration(
              seconds: now.second,
              milliseconds: now.millisecond,
              microseconds: now.microsecond,
            );

    _textTimer = Timer(delay, () {
      if (!mounted || !_tickerModeEnabled) return;
      final next = _readNow();
      _now = next;
      if (!widget.showSeconds || !_animationsEnabled) _updateHands(next);
      if (widget.showTimeChip || widget.showDateChip) setState(() {});
      _scheduleTextTick();
    });
  }

  @override
  Widget build(BuildContext context) {
    final constraints = LayoutBuilder(
      builder: (context, box) {
        final maxWidth = box.maxWidth.isFinite ? box.maxWidth : 520.0;
        final maxHeight = box.maxHeight.isFinite ? box.maxHeight : maxWidth;
        final side = math.min(maxWidth, maxHeight).toDouble();
        final hasText = widget.showTimeChip || widget.showDateChip;
        final outerPadding = math.max(side * .035, hasText ? 8.0 : 4.0);
        final labelHeight = (side * .112).clamp(30.0, 60.0).toDouble();
        final dateHeight = (side * .068).clamp(26.0, 36.0).toDouble();
        final verticalGap = math.max(side * .016, 6.0);
        final labelSpace = (widget.showTimeChip ? labelHeight : 0.0) +
            (widget.showDateChip ? dateHeight : 0.0) +
            (widget.showTimeChip && widget.showDateChip ? verticalGap * 2 : 0);
        final dialSide = math.max(
          math.min(maxWidth, side - outerPadding * 2 - labelSpace),
          0.0,
        );

        return SizedBox(
          width: side,
          height: side,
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
                      child: _SquareDial(
                        handsTime: _handsTime,
                        showSeconds: widget.showSeconds,
                        faceColor: const Color(0xFFF7FFFC),
                        ink: const Color(0xFF123A43),
                        mutedInk: const Color(0xFF5D7C80),
                        accent: const Color(0xFF18A7B8),
                      ),
                    ),
                  ),
                ),
                if (widget.showDateChip) ...[
                  if (widget.showTimeChip) SizedBox(height: verticalGap),
                  SizedBox(
                    height: dateHeight,
                    child: Center(child: _buildDateText(side)),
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
    final fontSize = (side * .091).clamp(23.0, 46.0).toDouble();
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
          fontFamilyFallback: const ['Consolas', 'Roboto Mono', 'monospace'],
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: const Color(0xFF12313C),
          letterSpacing: 1.8,
          height: 1.1,
        ),
      ),
    );
  }

  Widget _buildDateText(double side) {
    final fontSize = (side * .027).clamp(10.0, 13.0).toDouble();
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xBFFFFFFB),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: const Color(0x66B6D7CD)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: const BoxDecoration(
                color: Color(0xFF18A7B8),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _formatDate(_now),
              style: TextStyle(
                fontFamily: 'Noto Sans SC',
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF4B6870),
                letterSpacing: .5,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDate(DateTime now) {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return '${now.month}月${now.day}日  ${weekdays[now.weekday - 1]}';
  }
}

class _SquareDial extends StatelessWidget {
  const _SquareDial({
    required this.handsTime,
    required this.showSeconds,
    required this.faceColor,
    required this.ink,
    required this.mutedInk,
    required this.accent,
  });

  final ValueListenable<DateTime> handsTime;
  final bool showSeconds;
  final Color faceColor;
  final Color ink;
  final Color mutedInk;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final radius = (constraints.maxWidth * .11).clamp(22.0, 48.0);
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFFFFFEF8),
                  faceColor.withAlpha(245),
                  const Color(0xFFDCEFE8),
                ],
                stops: const [0, .48, 1],
              ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: const Color(0xDDFFFFFF), width: 1.2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x25466D66),
                  blurRadius: 28,
                  spreadRadius: -7,
                  offset: Offset(0, 14),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius - 1),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(-.8, -.9),
                        radius: 1.45,
                        colors: [Color(0x80FFFFFF), Color(0x00FFFFFF)],
                      ),
                    ),
                  ),
                  CustomPaint(
                    painter: ClockDialFacePainter(
                      ink: ink,
                      mutedInk: mutedInk,
                      accent: accent,
                    ),
                  ),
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
