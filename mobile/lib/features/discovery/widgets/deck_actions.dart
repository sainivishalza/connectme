import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';


/// The row of round buttons under the deck: rewind, pass, super like, like.
class DeckActions extends StatelessWidget {
  const DeckActions({super.key, required this.onRewind, required this.onPass, required this.onSuperLike, required this.onLike});

  final VoidCallback? onRewind;
  final VoidCallback? onPass;
  final VoidCallback? onSuperLike;
  final VoidCallback? onLike;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, crossAxisAlignment: CrossAxisAlignment.center, children: [
      _Round(key: const Key('rewind'), tooltip: 'Rewind', icon: Icons.replay, size: 56, color: t.colorScheme.onSurfaceVariant, onPressed: onRewind),
      _Round(key: const Key('pass'), tooltip: 'Pass', icon: Icons.close, size: 56, color: t.colorScheme.onSurfaceVariant, onPressed: onPass),
      _Round(key: const Key('superlike'), tooltip: 'Super Like', icon: Icons.star_outline_rounded, size: 56, color: t.colorScheme.onSurface, onPressed: onSuperLike),
      _Round(key: const Key('like'), tooltip: 'Like', icon: Icons.favorite, size: 72, color: t.colorScheme.onSecondary, filled: true, strong: true, onPressed: onLike),
    ]);
  }
}

class _Round extends StatelessWidget {
  const _Round({super.key, required this.tooltip, required this.icon, required this.size, required this.color, required this.onPressed, this.filled = false, this.strong = false});
  final String tooltip;
  final IconData icon;
  final double size;
  final Color color;
  final VoidCallback? onPressed;
  final bool filled;

  /// The main action: a firmer buzz when pressed.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? t.colorScheme.secondary : t.colorScheme.surfaceContainerLow,
        border: filled ? null : Border.all(color: t.colorScheme.outlineVariant),
      ),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed == null
            ? null
            : () {
                strong ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick();
                onPressed!();
              },
        iconSize: size * 0.46,
        color: color,
        icon: Icon(icon),
        style: IconButton.styleFrom(minimumSize: Size.square(size), fixedSize: Size.square(size)),
      ),
    );
  }
}
