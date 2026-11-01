import 'package:flutter/animation.dart';

/// The 4-point spacing scale. Use these instead of loose numbers so rhythm
/// stays consistent: tight (x1-x3) inside a component, comfortable (x4-x6)
/// between components, generous (x8 and up) between sections.
class Space {
  Space._();
  static const x1 = 4.0;
  static const x2 = 8.0;
  static const x3 = 12.0;
  static const x4 = 16.0;
  static const x5 = 20.0;
  static const x6 = 24.0;
  static const x8 = 32.0;
  static const x10 = 40.0;
  static const x12 = 48.0;

  /// Horizontal padding of a screen.
  static const screen = x5;

  /// The smallest comfortable touch target.
  static const tap = 48.0;
}

/// How things move. Calm and deliberate: ease-out, no bounce, and always
/// skipped when the member asks for reduced motion.
class Motion {
  Motion._();
  static const quick = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 300);
  static const slow = Duration(milliseconds: 520);

  /// Delay between items of a staggered entrance.
  static const stagger = Duration(milliseconds: 70);

  static const curve = Curves.easeOutCubic;
}
