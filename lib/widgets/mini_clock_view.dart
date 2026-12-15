import 'dart:async';
import 'dart:ui' show FontFeature, PointerDeviceKind;

import 'package:flutter/gestures.dart' show kPrimaryMouseButton;
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../theme/glass_theme.dart';
import '../utils/time_format.dart';
import 'clock_widget.dart';
import 'glass_surface.dart';

/// Compact transparent clock used by the frameless always-on-top window.
class MiniClockView extends StatefulWidget {
  const MiniClockView({
    super.key,
    required this.onExpand,
    required this.onClose,
    required this.use24Hour,
    required this.showSeconds,
    this.smoothSeconds = true,
    required this.nativeBackdrop,
    this.now,
  });

  final VoidCallback onExpand;
  final VoidCallback onClose;
  final bool use24Hour;
  final bool showSeconds;
  final bool smoothSeconds;
  final bool nativeBackdrop;
  final DateTime Function()? now;

  @override
  State<MiniClockView> createState() => _MiniClockViewState();
}

class _MiniClockViewState extends State<MiniClockView> {
  static const _cornerRadius = 12.0;

  DateTime _now = DateTime.now();
  Timer? _clockTimer;
  bool _hovered = false;
  bool _focused = false;
  bool _tickerModeEnabled = true;
  bool _resolvedTickerMode = false;

  bool get _showControls => _hovered || _focused;

  DateTime _readNow() => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _now = _readNow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.of(context);
    if (!_resolvedTickerMode || enabled != _tickerModeEnabled) {
      _resolvedTickerMode = true;
      _tickerModeEnabled = enabled;
      _syncActivity();
    }
  }

  @override
  void didUpdateWidget(covariant MiniClockView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.now != widget.now ||
        oldWidget.showSeconds != widget.showSeconds) {
      _syncActivity();
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  void _syncActivity() {
    _clockTimer?.cancel();
    _clockTimer = null;
    _now = _readNow();
    if (_tickerModeEnabled) _scheduleClockUpdate(_now);
  }

  void _scheduleClockUpdate(DateTime sample) {
    if (!_tickerModeEnabled) return;
    final seconds = widget.showSeconds ? 1 : 60 - sample.second;
    // Round up to a whole millisecond so the final sub-ms before a
    // clock boundary cannot schedule a series of zero-delay timers.
    final delay = Duration(milliseconds: seconds * 1000 - sample.millisecond);
    _clockTimer = Timer(
      delay,
      () {
        if (!mounted || !_tickerModeEnabled) return;
        final next = _readNow();
        setState(() => _now = next);
        _scheduleClockUpdate(next);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // The frameless view needs Material text defaults. Fill the fallback's
    // narrow border inset so the black Windows surface cannot show through.
    return Material(
      type: widget.nativeBackdrop
          ? MaterialType.transparency
          : MaterialType.canvas,
      color: widget.nativeBackdrop ? null : GlassPalette.fallbackRaised,
      borderRadius: BorderRadius.circular(_cornerRadius),
      clipBehavior: Clip.antiAlias,
      child: _buildClock(),
    );
  }

  Widget _buildClock() {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GlassSurface(
        nativeBackdrop: widget.nativeBackdrop,
        radius: _cornerRadius,
        padding: const EdgeInsets.fromLTRB(12, 3, 12, 8),
        child: Column(
          children: [
            SizedBox(
              height: 28,
              child: AnimatedOpacity(
                opacity: _showControls ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: IgnorePointer(
                  ignoring: !_showControls,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      _MiniActionButton(
                        icon: Icons.north_east_rounded,
                        tooltip: '展开时钟',
                        onPressed: widget.onExpand,
                        onFocusHighlight: _setFocused,
                      ),
                      const SizedBox(width: 4),
                      _MiniActionButton(
                        icon: Icons.close_rounded,
                        tooltip: '关闭迷你时钟',
                        onPressed: widget.onClose,
                        onFocusHighlight: _setFocused,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: Listener(
                onPointerDown: _startDragging,
                child: Center(
                  child: ClockWidget(
                    showTimeChip: false,
                    showDateChip: false,
                    use24Hour: widget.use24Hour,
                    showSeconds: widget.showSeconds,
                    smoothSeconds: widget.smoothSeconds,
                    now: widget.now,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 1),
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xCCEBF4FF),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: Colors.white.withAlpha(220)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1C314C55),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formatClock(
                        _now,
                        use24Hour: widget.use24Hour,
                        showSeconds: widget.showSeconds,
                      ),
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(
                        color: GlassPalette.ink,
                        fontFamily: GlassTheme.clockFontFamily,
                        fontFamilyFallback: [GlassTheme.bodyFontFamily],
                        fontSize: 20,
                        fontFeatures: [FontFeature.tabularFigures()],
                        fontWeight: FontWeight.w700,
                        letterSpacing: .2,
                      ),
                    ),
                  ),
                  Text(
                    '${_now.month}月${_now.day}日  ${_weekdays[_now.weekday - 1]}',
                    style: const TextStyle(
                      color: GlassPalette.ink,
                      fontSize: 10,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _setFocused(bool focused) {
    if (_focused == focused || !mounted) return;
    setState(() => _focused = focused);
  }

  void _startDragging(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons & kPrimaryMouseButton == 0) {
      return;
    }
    unawaited(windowManager.startDragging());
  }

  static const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
}

class _MiniActionButton extends StatelessWidget {
  const _MiniActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    required this.onFocusHighlight,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final ValueChanged<bool> onFocusHighlight;

  @override
  Widget build(BuildContext context) {
    return FocusableActionDetector(
      onShowFocusHighlight: onFocusHighlight,
      child: Material(
        color: Colors.white.withAlpha(72),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: SizedBox.square(
          dimension: 26,
          child: IconButton(
            icon: Icon(icon),
            tooltip: tooltip,
            iconSize: 14,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 26, height: 26),
            color: GlassPalette.ink,
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}
