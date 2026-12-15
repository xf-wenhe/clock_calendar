import 'package:flutter/material.dart';

import '../theme/glass_theme.dart';

/// Keeps the clock visible while the secondary pane switches between calendar
/// and stopwatch. The supplied pages remain mounted so their state survives a
/// switch.
class ClockWorkspace extends StatefulWidget {
  const ClockWorkspace({
    super.key,
    required this.clock,
    required this.calendar,
    required this.stopwatch,
    required this.showStopwatch,
  });

  final Widget clock;
  final Widget calendar;
  final Widget stopwatch;
  final bool showStopwatch;

  @override
  State<ClockWorkspace> createState() => _ClockWorkspaceState();
}

class _ClockWorkspaceState extends State<ClockWorkspace> {
  final _clockKey = GlobalKey();
  final _secondaryKey = GlobalKey();
  final _vertical = ScrollController(keepScrollOffset: false);

  @override
  void didUpdateWidget(covariant ClockWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showStopwatch != oldWidget.showStopwatch) {
      _revealSelectedPane();
    }
  }

  // The navigation bar sits outside this scroll view. A switch to stopwatch
  // must actually expose the controls on short screens. Do not reposition
  // the view on subsequent timer ticks, keyboard focus changes or resizes.
  void _revealSelectedPane() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_vertical.hasClients) return;
      final target = _secondaryKey.currentContext?.findRenderObject();
      if (target != null && target.attached) {
        _vertical.position.ensureVisible(target);
      }
    });
  }

  @override
  void dispose() {
    _vertical.dispose();
    super.dispose();
  }

  Widget get clock => KeyedSubtree(key: _clockKey, child: widget.clock);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final isWide = constraints.hasBoundedHeight &&
            constraints.hasBoundedWidth &&
            ((width >= 720 && height >= 474) ||
                (width >= 806 && height >= 406));

        if (isWide) {
          final inset = height < 544 ? 10.0 : 18.0;
          return Center(
              child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: 1740, maxHeight: 1024),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 43,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 18, 4),
                          child: Center(child: clock),
                        ),
                      ),
                      Expanded(
                        flex: 57,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                              0, inset, width < 960 ? 15 : 26, inset),
                          child: _secondaryPane(),
                        ),
                      ),
                    ],
                  )));
        }

        // A short window scrolls the whole workspace rather than squeezing the
        // month into a few rows. Both panes keep useful, finite dimensions.
        if (widget.showStopwatch && !_vertical.hasClients) {
          _revealSelectedPane();
        }
        final available = (height - 72).clamp(170.0, 420.0);
        final clockHeight =
            (width * .84).clamp(285.0, 420.0).clamp(0.0, available);
        return SingleChildScrollView(
          controller: _vertical,
          primary: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: clockHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(child: clock),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 542,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      width < 490 ? 9 : 16, 0, width < 490 ? 9 : 16, 14),
                  child: _secondaryPane(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _secondaryPane() {
    // IndexedStack keeps the inactive pane mounted. A paused ticker alone
    // doesn't prevent the Tab key or old focus requests from reaching it.
    final active = TickerMode.of(context);
    Widget pane(bool selected, Widget child) => ExcludeFocus(
          excluding: !active || !selected,
          child: TickerMode(enabled: selected, child: child),
        );
    return DecoratedBox(
      key: _secondaryKey,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xbaf7fbff), Color(0x88eef7ff)]),
        border: Border.all(color: GlassPalette.edge),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0f2c5176),
              offset: Offset(0, 8),
              blurRadius: 20,
              spreadRadius: -8)
        ],
      ),
      child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(26),
          clipBehavior: Clip.antiAlias,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              child: IndexedStack(
                index: widget.showStopwatch ? 1 : 0,
                sizing: StackFit.expand,
                children: [
                  pane(!widget.showStopwatch, widget.calendar),
                  pane(widget.showStopwatch, widget.stopwatch),
                ],
              ))),
    );
  }
}
