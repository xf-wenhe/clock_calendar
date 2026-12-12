import 'dart:math' as math;

import 'package:clock_calendar_app/widgets/clock_dial_geometry.dart';
import 'package:clock_calendar_app/widgets/clock_dial_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mini dial cardinal labels keep their readable minimum size', () {
    expect(dialCardinalFontSize(160), 11);
    expect(dialCardinalFontSize(400), 22);
  });

  final frame = RRect.fromRectAndRadius(
    const Rect.fromLTWH(0, 0, 200, 200),
    const Radius.circular(28),
  );

  test('cardinal tick rays meet the rounded square straight edges', () {
    final top = dialBoundary(frame, -math.pi / 2);
    final right = dialBoundary(frame, 0);
    final bottom = dialBoundary(frame, math.pi / 2);
    final left = dialBoundary(frame, math.pi);

    expect(top.dx, closeTo(100, .01));
    expect(top.dy, closeTo(0, .01));
    expect(right.dx, closeTo(200, .01));
    expect(right.dy, closeTo(100, .01));
    expect(bottom.dx, closeTo(100, .01));
    expect(bottom.dy, closeTo(200, .01));
    expect(left.dx, closeTo(0, .01));
    expect(left.dy, closeTo(100, .01));
  });

  test('diagonal tick rays reach the rounded corner arc', () {
    final diagonal = dialBoundary(frame, -math.pi / 4);

    expect((diagonal - frame.outerRect.center).distance, greaterThan(100));
    expect(frame.contains(diagonal), isTrue);
    expect(diagonal.dx, inInclusiveRange(0, 200));
    expect(diagonal.dy, inInclusiveRange(0, 200));
  });

  test('all 60 tick endpoints remain finite and within the rounded square', () {
    for (var index = 0; index < 60; index++) {
      final angle = (index * 6 - 90) * math.pi / 180;
      final point = dialBoundary(frame, angle);

      expect(point.dx.isFinite, isTrue, reason: 'tick $index x');
      expect(point.dy.isFinite, isTrue, reason: 'tick $index y');
      expect(frame.contains(point), isTrue, reason: 'tick $index');
    }
  });
}
