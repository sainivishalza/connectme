import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';

/// A frosted panel: what is behind it shows through, softly blurred. Used for
/// surfaces that float over content (the tab bar, sheets), where it gives depth
/// without a heavy shadow.
///
/// Built on Flutter's own `BackdropFilter`, with no package. It is solid, not
/// see-through, when the phone's high-contrast setting is on, because blur
/// behind text is the first thing that setting exists to remove.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    required this.tint,
    this.radius = Radii.pill,
    this.blur = 22,
    this.opacity = 0.74,
    this.padding = EdgeInsets.zero,
    this.shadow = true,
  });

  final Widget child;

  /// The colour of the glass. It is mixed with what is behind it.
  final Color tint;
  final double radius;

  /// How far the background is blurred, in logical pixels of sigma.
  final double blur;

  /// How much of [tint] covers the blur (0 to 1).
  final double opacity;
  final EdgeInsetsGeometry padding;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final solid = MediaQuery.highContrastOf(context);
    final shape = BorderRadius.circular(radius);
    final body = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: solid ? 1 : opacity),
        borderRadius: shape,
        // A hairline of light along the edge is what makes it read as glass.
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: child,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: shadow ? [BoxShadow(color: Palette.midnight.withValues(alpha: 0.22), blurRadius: 26, offset: const Offset(0, 10))] : null,
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: solid
            ? body
            : BackdropFilter(key: const Key('glass_blur'), filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: body),
      ),
    );
  }
}
