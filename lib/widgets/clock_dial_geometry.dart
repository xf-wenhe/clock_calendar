import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Returns the point where a ray from the frame center meets its rounded edge.
///
/// A ray search handles both straight sides and rounded corners with the same
/// calculation, keeping every minute marker aligned to the square dial frame.
Offset dialBoundary(RRect frame, double angle) {
  final center = frame.outerRect.center;
  final bounds = frame.outerRect;
  final extent = bounds.longestSide;
  if (bounds.isEmpty || !angle.isFinite || !extent.isFinite || extent <= 0) {
    return center;
  }

  final direction = Offset(math.cos(angle), math.sin(angle));
  var inside = 0.0;
  var outside = extent * 2;
  for (var i = 0; i < 24; i++) {
    final distance = (inside + outside) / 2;
    if (frame.contains(center + direction * distance)) {
      inside = distance;
    } else {
      outside = distance;
    }
  }
  return center + direction * inside;
}
