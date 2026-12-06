import 'package:flutter/animation.dart';

/// One vocabulary for motion across the whole product.
///
/// Anything animated should pull its timing from here so the app feels like a
/// single object. The rule of thumb: UI feedback is 120–200ms, surface
/// transitions 280–420ms, cinematic hero moments 700–1200ms.
abstract final class Motion {
  // ---- durations ----------------------------------------------------------
  static const instant = Duration(milliseconds: 90);
  static const fast = Duration(milliseconds: 160);
  static const normal = Duration(milliseconds: 260);
  static const slow = Duration(milliseconds: 420);
  static const glacial = Duration(milliseconds: 720);
  static const cinematic = Duration(milliseconds: 1100);

  // ---- curves -------------------------------------------------------------
  /// The house curve: a decisive ease-out with a long, quiet tail.
  static const Curve out = Cubic(0.16, 1, 0.3, 1);
  static const Curve inOut = Cubic(0.65, 0, 0.35, 1);
  static const Curve inCurve = Cubic(0.7, 0, 0.84, 0);
  static const Curve spring = Cubic(0.34, 1.56, 0.64, 1);
  static const Curve overshoot = Cubic(0.22, 1.4, 0.36, 0.95);
  static const Curve anticipate = Cubic(0.6, -0.28, 0.735, 0.045);

  // ---- delays -------------------------------------------------------------
  /// Per-item stagger used by lists, grids and split text.
  static Duration stagger(int index, {int step = 45, int max = 600}) =>
      Duration(milliseconds: (index * step).clamp(0, max));
}

/// Viewport-relative breakpoints. The admin shell is desktop-first but has a
/// compact mode for narrow browser windows.
abstract final class Breakpoints {
  static const compact = 760.0;
  static const medium = 1100.0;
  static const wide = 1500.0;

  static bool isCompact(double w) => w < compact;
  static bool isMedium(double w) => w >= compact && w < medium;
}
