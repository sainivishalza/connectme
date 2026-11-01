import 'package:flutter/material.dart';

/// Primary button that shows progress and ignores taps while busy.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.outlined = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final bool outlined;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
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
