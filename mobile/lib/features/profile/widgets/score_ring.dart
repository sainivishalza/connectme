import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/spacing.dart';

/// A ring that fills clockwise from the top: the profile score as a picture.
/// It grows to the score when it appears; with reduced motion it is simply
/// there. The number and the caption are drawn by the caller in the middle.
class ScoreRing extends StatelessWidget {
  const ScoreRing({super.key, required this.percent, this.size = 200, this.strokeWidth = 14, this.child});

  final int percent;
  final double size;
  final double strokeWidth;

  /// Drawn in the middle of the ring.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final target = (percent.clamp(0, 100)) / 100;
    final still = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: still ? target : 0, end: target),
        duration: still ? Duration.zero : Motion.slow,
        curve: Curves.easeOutCubic,
        builder: (context, value, child) => CustomPaint(
          key: const Key('score_ring_paint'),
          painter: ScoreRingPainter(value: value, track: t.colorScheme.surfaceContainerHighest, color: t.colorScheme.secondary, strokeWidth: strokeWidth),
          child: Center(child: child),
        ),
        child: child,
      ),
    );
  }
}

class ScoreRingPainter extends CustomPainter {
  const ScoreRingPainter({required this.value, required this.track, required this.color, required this.strokeWidth});

  /// 0 to 1.
  final double value;
  final Color track;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset(strokeWidth / 2, strokeWidth / 2) & Size(size.width - strokeWidth, size.height - strokeWidth);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, base..color = track);
    if (value > 0) {
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value.clamp(0, 1), false, base..color = color);
    }
  }

  @override
  bool shouldRepaint(ScoreRingPainter old) => old.value != value || old.track != track || old.color != color || old.strokeWidth != strokeWidth;
}
