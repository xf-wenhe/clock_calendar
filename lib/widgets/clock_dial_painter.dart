import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'clock_dial_geometry.dart';

/// Static square face: outer minute marks, fine index ring, and four numerals.
class ClockDialFacePainter extends CustomPainter {
  const ClockDialFacePainter({
    required this.ink,
    required this.mutedInk,
    required this.accent,
  });

  final Color ink;
  final Color mutedInk;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    if (side <= 0) return;

    final centeredRect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: side,
      height: side,
    );
    final inset = side * .055;
    final rect = centeredRect.deflate(inset);
    final frame = RRect.fromRectAndRadius(
      rect,
      Radius.circular(side * .105),
    );
    final center = frame.outerRect.center;

    canvas.drawRRect(
      frame,
      Paint()
        ..color = accent.withAlpha(34)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(side * .0018, .6),
    );

    final minuteTrack = frame.outerRect.deflate(side * .028);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        minuteTrack,
        Radius.circular(math.max(side * .076, 1)),
      ),
      Paint()
        ..color = mutedInk.withAlpha(36)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(side * .0012, .45),
    );

    for (var index = 0; index < 60; index++) {
      final angle = (index * 6 - 90) * math.pi / 180;
      final major = index % 5 == 0;
      final width = math.max(side * (major ? .006 : .0023), major ? 1.35 : .65);
      final length = side * (major ? .047 : .019);
      final direction = Offset(math.cos(angle), math.sin(angle));
      final edge = dialBoundary(frame, angle);
      final outer = edge - direction * width;
      final inner = outer - direction * length;
      canvas.drawLine(
        inner,
        outer,
        Paint()
          ..color = (major ? ink : mutedInk).withAlpha(major ? 185 : 94)
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }

    _drawCardinalLabels(canvas, size, center, side);
  }

  void _drawCardinalLabels(
      Canvas canvas, Size size, Offset center, double side) {
    final labelOffset = side * .335;
    final fontSize = dialCardinalFontSize(side);
    final labels = <(String, double)>[
      ('12', -math.pi / 2),
      ('3', 0),
      ('6', math.pi / 2),
      ('9', math.pi),
    ];

    for (final (text, angle) in labels) {
      final textPainter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: ink.withAlpha(225),
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final labelCenter =
          center + Offset(math.cos(angle), math.sin(angle)) * labelOffset;
      textPainter.paint(
        canvas,
        labelCenter - Offset(textPainter.width / 2, textPainter.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant ClockDialFacePainter oldDelegate) =>
      oldDelegate.ink != ink ||
      oldDelegate.mutedInk != mutedInk ||
      oldDelegate.accent != accent;
}

double dialCardinalFontSize(double side) =>
    math.max(side * .055, 11.0).toDouble();

/// Hands are repainted from the value listenable without rebuilding the face.
class ClockDialHandsPainter extends CustomPainter {
  ClockDialHandsPainter({
    required this.time,
    required this.showSeconds,
    required this.ink,
    required this.accent,
  }) : super(repaint: time);

  final ValueListenable<DateTime> time;
  final bool showSeconds;
  final Color ink;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    if (side <= 0) return;
    final center = size.center(Offset.zero);
    final now = time.value;
    final second = now.second + now.millisecond / 1000;
    final minute = now.minute + second / 60;
    final hour = now.hour % 12 + minute / 60;
    final hourAngle = hour * math.pi / 6 - math.pi / 2;
    final minuteAngle = minute * math.pi / 30 - math.pi / 2;
    final secondAngle = second * math.pi / 30 - math.pi / 2;

    _drawHand(
      canvas,
      center,
      hourAngle,
      side * .235,
      math.max(side * .012, 2.6),
    );
    _drawHand(
      canvas,
      center,
      minuteAngle,
      side * .345,
      math.max(side * .008, 1.8),
    );

    if (showSeconds) {
      _drawSecondHand(canvas, center, secondAngle, side * .395, side);
    }
    _drawCenterHub(canvas, center, side);
  }

  void _drawHand(
    Canvas canvas,
    Offset center,
    double angle,
    double length,
    double width,
  ) {
    final direction = Offset(math.cos(angle), math.sin(angle));
    final tip = center + direction * length;
    final tail = center - direction * (length * .13);
    canvas.drawLine(
      tail,
      tip,
      Paint()
        ..color = Colors.white.withAlpha(205)
        ..strokeWidth = width + 2.3
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      tail,
      tip,
      Paint()
        ..color = ink
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      center,
      tip,
      Paint()
        ..color = Colors.white.withAlpha(95)
        ..strokeWidth = math.max(width * .18, .55)
        ..strokeCap = StrokeCap.round,
    );
  }

  void _drawSecondHand(
    Canvas canvas,
    Offset center,
    double angle,
    double length,
    double side,
  ) {
    final direction = Offset(math.cos(angle), math.sin(angle));
    final tip = center + direction * length;
    final tail = center - direction * (length * .18);
    canvas.drawCircle(
      tip,
      side * .017,
      Paint()
        ..color = accent.withAlpha(95)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, side * .023),
    );
    canvas.drawLine(
      tail,
      tip,
      Paint()
        ..color = accent.withAlpha(90)
        ..strokeWidth = math.max(side * .014, 2.4)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      tail,
      tip,
      Paint()
        ..color = accent
        ..strokeWidth = math.max(side * .0042, .9)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      tip,
      math.max(side * .008, 1.7),
      Paint()..color = accent,
    );
  }

  void _drawCenterHub(Canvas canvas, Offset center, double side) {
    canvas.drawCircle(
      center,
      math.max(side * .026, 4.4),
      Paint()..color = Colors.white.withAlpha(230),
    );
    canvas.drawCircle(
      center,
      math.max(side * .016, 2.8),
      Paint()..color = accent,
    );
    canvas.drawCircle(
      center,
      math.max(side * .007, 1.5),
      Paint()..color = ink,
    );
  }

  @override
  bool shouldRepaint(covariant ClockDialHandsPainter oldDelegate) =>
      oldDelegate.time != time ||
      oldDelegate.showSeconds != showSeconds ||
      oldDelegate.ink != ink ||
      oldDelegate.accent != accent;
}
