import 'package:material_ui/material_ui.dart';

import '../../core/theme/spacing.dart';
import '../../core/theme/tokens.dart';

/// A quiet placeholder block with a slow light passing over it, shown where
/// content is on its way. Prefer this to a spinner for lists and cards: the
/// screen keeps its shape while it loads. With reduced motion it stays still.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height = 16, this.radius = 8, this.circle = false});
  final double? width;
  final double height;
  final double radius;

  /// A round placeholder (an avatar); [height] is then also the width.
  final bool circle;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  bool _moving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final move = !MediaQuery.of(context).disableAnimations;
    if (move == _moving) return;
    _moving = move;
    move ? _c.repeat() : _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final base = s.surfaceContainerHigh;
    final glint = Color.alphaBlend(s.onSurface.withValues(alpha: 0.07), base);
    final w = widget.circle ? widget.height : widget.width;
    return Semantics(
      label: 'Loading',
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Container(
          width: w,
          height: widget.height,
          decoration: BoxDecoration(
            shape: widget.circle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: widget.circle ? null : BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [base, glint, base],
              stops: [(_c.value - 0.3).clamp(0.0, 1.0), _c.value, (_c.value + 0.3).clamp(0.0, 1.0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// A list row placeholder: an avatar and two lines of text.
class SkeletonRow extends StatelessWidget {
  const SkeletonRow({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(horizontal: Space.screen, vertical: Space.x3),
        child: Row(children: [
          Skeleton(circle: true, height: 52),
          SizedBox(width: Space.x4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Skeleton(width: 140, height: 14),
              SizedBox(height: Space.x2),
              Skeleton(height: 12),
            ]),
          ),
        ]),
      );
}

/// A screenful of row placeholders, for a list that is on its way.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 6});
  final int count;

  @override
  Widget build(BuildContext context) => ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: Space.x2),
        children: [for (var i = 0; i < count; i++) const SkeletonRow()],
      );
}

/// A grid of tile placeholders, in the same 4:5 shape and spacing as the real tiles.
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({super.key, required this.columns, this.count = 6});
  final int columns;
  final int count;

  @override
  Widget build(BuildContext context) => GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 4 / 5),
        itemCount: count,
        itemBuilder: (_, _) => LayoutBuilder(
          builder: (context, c) => Skeleton(width: c.maxWidth, height: c.maxHeight, radius: Radii.card),
        ),
      );
}

/// A profile card placeholder, in the same 4:5 shape as the real card.
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key});

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 4 / 5,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.card),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          padding: const EdgeInsets.all(Space.x5),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Skeleton(width: 180, height: 26, radius: 10),
              SizedBox(height: Space.x3),
              Skeleton(width: 120, height: 14),
            ],
          ),
        ),
      );
}
