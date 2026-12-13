import 'package:flutter/material.dart';

import 'glass_surface.dart';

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
    this.nativeBackdrop = false,
  });

  final Widget clock;
  final Widget calendar;
  final Widget stopwatch;
  final bool showStopwatch;
  final bool nativeBackdrop;

  @override
  State<ClockWorkspace> createState() => _ClockWorkspaceState();
}

class _ClockWorkspaceState extends State<ClockWorkspace> {
  final _clockKey = GlobalKey();
  final _secondaryKey = GlobalKey();

  Widget get clock => KeyedSubtree(key: _clockKey, child: widget.clock);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final isWide =
            width >= 840 && constraints.hasBoundedHeight && height >= 560;

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 56,
                child: _panel(
                  child: clock,
                  padding: const EdgeInsets.all(14),
                  prominent: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 44,
                child: _panel(
                  child: _secondaryPane(),
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                ),
              ),
            ],
          );
        }

        final secondaryPane = _panel(
          child: _secondaryPane(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        );
        final clockPanel = _panel(
          child: clock,
          padding: const EdgeInsets.all(10),
        );

        // A short window scrolls the whole workspace rather than squeezing the
        // month into a few rows. Both panes keep useful, finite dimensions.
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: (width * .86).clamp(280.0, 420.0),
                child: clockPanel,
              ),
              const SizedBox(height: 12),
              SizedBox(height: 500, child: secondaryPane),
            ],
          ),
        );
      },
    );
  }

  Widget _panel({
    required Widget child,
    required EdgeInsetsGeometry padding,
    bool prominent = false,
  }) {
    return GlassSurface(
      nativeBackdrop: widget.nativeBackdrop,
      radius: prominent ? 24 : 22,
      prominent: prominent,
      padding: padding,
      child: child,
    );
  }

  Widget _secondaryPane() {
    return KeyedSubtree(
      key: _secondaryKey,
      child: IndexedStack(
        index: widget.showStopwatch ? 1 : 0,
        sizing: StackFit.expand,
        children: [
          TickerMode(enabled: !widget.showStopwatch, child: widget.calendar),
          TickerMode(enabled: widget.showStopwatch, child: widget.stopwatch),
        ],
      ),
    );
  }
}
