import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

/// Static circular face with a fine minute track and four clear numerals.
class ClockDialFacePainter extends CustomPainter {
  const ClockDialFacePainter({
    required this.ink,
    required this.mutedInk,
    required this.accent,
    this.minuteOfDay,
  });

  final Color ink;
  final Color mutedInk;
  final Color accent;
  final int? minuteOfDay;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    if (side <= 0) return;

    final center = size.center(Offset.zero);
    final rimRadius = side * .455;

    canvas.drawCircle(
      center,
      rimRadius,
      Paint()
        ..color = mutedInk.withAlpha(44)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(side * .0018, .6),
    );

    canvas.drawCircle(
      center,
      side * .365,
      Paint()
        ..color = mutedInk.withAlpha(28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(side * .0012, .45),
    );

    for (var index = 0; index < 60; index++) {
      final angle = (index * 6 - 90) * math.pi / 180;
      final major = index % 5 == 0;
      final width = math.max(side * (major ? .006 : .0023), major ? 1.35 : .65);
      final length = side * (major ? .034 : .014);
      final direction = Offset(math.cos(angle), math.sin(angle));
      final outer = center + direction * side * .433;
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

    if (minuteOfDay != null && side >= 120) {
      _dayScene(canvas, center, side, minuteOfDay!);
    }
    _drawCardinalLabels(canvas, center, side);
  }

  /// A cut-paper view through the dial. It is based on local clock time only,
  /// not a weather feed or an estimate of astronomical sunrise.
  void _dayScene(Canvas canvas, Offset center, double side, int minute) {
    final time = minute / 60.0;
    final isNight = time < 6 || time >= 19;
    final daylight = ((time - 6) / 13).clamp(0.0, 1.0);
    final sunHeight = math.sin(daylight * math.pi);
    final dusk = 1.0 - math.min(sunHeight * 2.15, 1.0);
    Color swatch(int noon, int twilight, int night) => isNight
        ? Color(night)
        : Color.lerp(Color(noon), Color(twilight), dusk)!;
    final zenith = swatch(0xff68b7e4, 0xff5e789f, 0xff142954);
    final horizon = swatch(0xffe7f7ff, 0xffffddb1, 0xff699abb);
    final light = swatch(0xfffffce4, 0xffffe4ad, 0xfffff1cb);
    final lake = swatch(0xff83bfd9, 0xff88a3b8, 0xff255677);
    final shade = swatch(0xff205377, 0xff374866, 0xff102747);
    final outer = Rect.fromCircle(center: center, radius: side * .462);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(side * .008, 1.5);
    canvas.drawOval(outer, track..color = const Color(0xffdceaf4));
    if (minute > 0) {
      final sweep = (2 * math.pi * minute) / 1440;
      final tip =
          center + Offset.fromDirection(-math.pi / 2 + sweep, side * .462);
      canvas.drawArc(outer, -math.pi / 2, sweep, false, track..color = accent);
      canvas.drawCircle(tip, side * .013, Paint()..color = Colors.white);
      canvas.drawCircle(tip, side * .0095, Paint()..color = accent);
    }

    // All scenery is clipped to a unit disc inside the numerals. It is
    // cached behind the hands and painted at most once per civil minute.
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(side * .25);
    const disc = Rect.fromLTWH(-1, -1, 2, 2);
    canvas.clipPath(Path()..addOval(disc));
    canvas.drawRect(
        disc,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: const Alignment(0, .18),
            colors: [zenith, horizon],
          ).createShader(disc));
    if (isNight) {
      final stars = Paint()..color = const Color(0xcdf6f9ff);
      for (int i = 1; i <= 34; i++) {
        final x = math.sin(i * 47.7) * .89;
        final y = -((i * 19) % 37) / 42 - .06;
        canvas.drawCircle(Offset(x, y), i % 4 == 0 ? .012 : .0065, stars);
      }
    }
    final orbit = isNight ? ((time + 5) % 24) / 11 : daylight;
    final celestial =
        Offset(-.65 + orbit * 1.3, -.18 - .42 * math.sin(orbit * math.pi));
    canvas.drawCircle(
        celestial,
        .36,
        Paint()
          ..shader = RadialGradient(
                  colors: [light.withAlpha(105), light.withAlpha(0)])
              .createShader(Rect.fromCircle(center: celestial, radius: .36)));
    if (isNight) {
      final crescent = Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: celestial, radius: .125)),
        Path()
          ..addOval(Rect.fromCircle(
              center: celestial + const Offset(.066, -.043), radius: .115)),
      );
      canvas.drawPath(crescent, Paint()..color = light);
    } else {
      canvas.drawCircle(celestial, .128, Paint()..color = light);
      final breeze = Paint()
        ..color = Colors.white.withAlpha(126)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = .017;
      for (final (x, y, w) in const [
        (-.91, -.32, .48),
        (-.67, -.38, .34),
        (.24, -.24, .42),
        (.50, -.3, .27)
      ]) {
        canvas.drawLine(Offset(x, y), Offset(x + w, y), breeze);
      }
    }

    // Ridgelines and a flooded valley fading into the distance.
    final mountains = Path()
      ..moveTo(-1, -.09)
      ..lineTo(-.64, .02)
      ..lineTo(-.35, -.16)
      ..lineTo(-.13, .036)
      ..lineTo(.12, -.09)
      ..lineTo(.35, .04)
      ..lineTo(.59, -.2)
      ..lineTo(.76, -.1)
      ..lineTo(1, -.24)
      ..lineTo(1, .35)
      ..lineTo(-1, .35)
      ..close();
    canvas.drawPath(
        mountains, Paint()..color = Color.lerp(zenith, horizon, .5)!);
    final hills = Path()
      ..moveTo(-1, -.18)
      ..cubicTo(-.54, -.09, -.47, .145, .02, .18)
      ..lineTo(.02, .25)
      ..lineTo(-1, .25)
      ..close()
      ..moveTo(.09, .24)
      ..cubicTo(.57, .11, .74, -.048, 1, -.08)
      ..lineTo(1, .25)
      ..lineTo(.09, .25)
      ..close();
    canvas.drawPath(hills, Paint()..color = Color.lerp(zenith, shade, .59)!);
    const water = Rect.fromLTWH(-1, .24, 2, .76);
    canvas.drawRect(
        water,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(horizon, lake, .25)!, lake],
          ).createShader(water));
    final gleam = Paint()
      ..strokeCap = StrokeCap.round
      ..color = light.withAlpha(176);
    for (int i = 0; i < 12; i++) {
      final y = .26 + i * .044;
      final x = celestial.dx + math.sin(i * 3.71) * .062;
      final w = .015 + math.sin(i * 2.63).abs() * .09;
      canvas.drawLine(Offset(x - w, y), Offset(x + w, y),
          gleam..strokeWidth = i.isEven ? .013 : .007);
    }
    // A little peninsula of spruce trees silhouettes the left bank.
    final bank = Path()
      ..moveTo(-1, .05)
      ..lineTo(-.83, .16)
      ..lineTo(-.61, .26)
      ..quadraticBezierTo(-.37, .29, -.24, .35)
      ..lineTo(-1, .35)
      ..close();
    for (final (x, y, h) in const [
      (-.88, .22, .29),
      (-.81, .26, .37),
      (-.74, .27, .24),
      (-.66, .29, .31),
      (-.57, .3, .17),
      (-.49, .31, .1)
    ]) {
      bank.moveTo(x - h * .21, y);
      bank.lineTo(x, y - h);
      bank.lineTo(x + h * .21, y);
      bank.close();
    }
    canvas.drawPath(bank, Paint()..color = shade);
    final near = Path()
      ..moveTo(1, .45)
      ..lineTo(.74, .61)
      ..cubicTo(.61, .71, .23, .69, -.2, .96)
      ..lineTo(-.2, 1)
      ..lineTo(1, 1)
      ..close();
    canvas.drawPath(near, Paint()..color = shade.withAlpha(198));
    final boat = Path()
      ..moveTo(.14, .51)
      ..lineTo(.42, .51)
      ..lineTo(.36, .555)
      ..lineTo(.18, .555)
      ..close();
    final sail = Path()
      ..moveTo(.27, .267)
      ..lineTo(.27, .49)
      ..lineTo(.154, .49)
      ..close()
      ..moveTo(.29, .305)
      ..quadraticBezierTo(.374, .402, .39, .47)
      ..lineTo(.29, .49)
      ..close();
    canvas.drawPath(boat, Paint()..color = shade);
    canvas.drawPath(sail, Paint()..color = light);
    canvas.restore();
  }

  void _drawCardinalLabels(Canvas canvas, Offset center, double side) {
    final labelOffset = side * .305;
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
            fontFamily: 'Cascadia Mono',
            color: (text == '12' ? accent : ink).withAlpha(225),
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
      textPainter.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant ClockDialFacePainter oldDelegate) =>
      oldDelegate.ink != ink ||
      oldDelegate.minuteOfDay != minuteOfDay ||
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
