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
                flex: 44,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 16, 4),
                  child: Center(child: clock),
                ),
              ),
              Container(width: 1, color: GlassPalette.edgeSoft),
              Expanded(
                flex: 56,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 16, 4),
                  child: _secondaryPane(),
                ),
              ),
            ],
          );
        }

        // A short window scrolls the whole workspace rather than squeezing the
        // month into a few rows. Both panes keep useful, finite dimensions.
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: (width * .9).clamp(320.0, 470.0),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(child: clock),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Divider(height: 1, color: GlassPalette.edgeSoft),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 520,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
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
