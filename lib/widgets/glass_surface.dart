import 'package:flutter/material.dart';

import '../theme/glass_theme.dart';

/// A cool glass tint over the native window backdrop, with an opaque fallback.
///
/// This widget does not blur content itself. [nativeBackdrop] selects the
/// low-opacity tint after the runner successfully configures DWM. Windows does
/// not expose a query for whether the final Flutter pixels show that material;
/// the app uses an opaque surface when DWM rejects the configuration.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.nativeBackdrop = false,
    this.prominent = false,
    this.radius = 16,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final bool nativeBackdrop;
  final bool prominent;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    final innerRadius = BorderRadius.circular(
      (radius - 1).clamp(0.0, radius).toDouble(),
    );
    final edge = prominent
        ? const Color(0xE6FFFFFF)
        : nativeBackdrop
            ? GlassPalette.edge
            : const Color(0xFFBDD3E8);
    final nativeColors = prominent
        ? const [Color(0x80F4F9FF), Color(0x72D2E9FF), Color(0x5BB6DFFF)]
        : const [Color(0x69EDF6FF), Color(0x59D6EAFF), Color(0x49B8E0FF)];
    final fallbackColors = prominent
        ? const [Color(0xFFFFFFFF), Color(0xFFF0F7FF)]
        : const [GlassPalette.fallbackRaised, GlassPalette.fallback];
    final gradient = nativeBackdrop
        ? LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: nativeColors,
            stops: const [0, 0.56, 1],
          )
        : LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: fallbackColors,
          );

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: edge, width: 1),
        boxShadow: [
          BoxShadow(
            color: nativeBackdrop
                ? const Color(0x28375980)
                : const Color(0x1C375980),
            blurRadius: prominent ? 30 : 22,
            spreadRadius: prominent ? -8 : -6,
            offset: Offset(0, prominent ? 14 : 10),
          ),
          const BoxShadow(
            color: Color(0xBFFFFFFF),
            blurRadius: 1,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: ClipRRect(
          borderRadius: innerRadius,
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: gradient,
            ),
            child: Stack(
              children: [
                Padding(padding: padding, child: child),
                Positioned(
                  top: 0,
                  left: radius * 0.8,
                  right: radius * 0.8,
                  height: 1,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            Colors.white.withAlpha(nativeBackdrop ? 185 : 240),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
