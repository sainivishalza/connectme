import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';

/// Primary button that shows progress and ignores taps while busy.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.outlined = false,
    this.icon,
    this.light,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final bool outlined;
  final IconData? icon;

  /// A primary button in a mode's own light (a gradient pill with that light's ink)
  /// for the one call to action of a mode's screen. Ignored when [outlined].
  final ModeLight? light;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final l = light;
    if (l != null && !outlined) return _LightButton(label: label, icon: icon, busy: busy, onPressed: busy ? null : onPressed, light: l);
    final ink = outlined ? s.onSurface : s.onPrimary;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy) ...[
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: ink)),
          const SizedBox(width: 10),
        ] else if (icon != null) ...[
          Icon(icon, size: 18),
          const SizedBox(width: 8),
        ],
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );
    final cb = busy ? null : onPressed;
    // Busy is not disabled: keep the button's own colours so it reads as "working".
    return outlined
        ? OutlinedButton(
            onPressed: cb,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              disabledForegroundColor: busy ? s.onSurface : null,
            ),
            child: child)
        : FilledButton(
            onPressed: cb,
            style: busy ? FilledButton.styleFrom(disabledBackgroundColor: s.primary, disabledForegroundColor: s.onPrimary) : null,
            child: child);
  }
}

/// The pill itself: a gradient in the mode's light, its ink for text, a soft glow.
class _LightButton extends StatelessWidget {
  const _LightButton({required this.label, required this.icon, required this.busy, required this.onPressed, required this.light});
  final String label;
  final IconData? icon;
  final bool busy;
  final VoidCallback? onPressed;
  final ModeLight light;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final off = onPressed == null && !busy;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: off ? 0.5 : 1,
        child: Container(
          height: 54,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.pill),
            boxShadow: off ? null : [BoxShadow(color: light.solid.withValues(alpha: 0.32), blurRadius: 22, offset: const Offset(0, 8))],
          ),
          child: Material(
            color: Colors.transparent,
            child: Ink(
              decoration: BoxDecoration(gradient: light.gradient, borderRadius: BorderRadius.circular(Radii.pill)),
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.pill),
                onTap: onPressed,
                child: Center(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (busy) ...[
                      SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: light.ink)),
                      const SizedBox(width: 10),
                    ] else if (icon != null) ...[
                      Icon(icon, size: 20, color: light.ink),
                      const SizedBox(width: 8),
                    ],
                    Flexible(child: Text(label, textAlign: TextAlign.center, style: t.textTheme.labelLarge?.copyWith(color: light.ink))),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
