import 'package:material_ui/material_ui.dart';

import '../../../core/theme/spacing.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_button.dart';

/// The longest a status can be (the server enforces the same limit).
const kStatusMax = 50;

/// One-tap statuses, for people who do not want to think of one.
const kStatusPresets = [
  'Free this weekend',
  'Up for a coffee',
  'Out tonight',
  'Travelling',
  'Busy this week',
  'Just here to chat',
];

/// A person's status as a small pill: a dot and a short line. On a photo it is
/// light glass ([onDark]); elsewhere it is a quiet tinted pill.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.text, this.onDark = false, this.maxLines = 1});
  final String text;
  final bool onDark;

  /// How many lines the text may take: one on a card, two where there is room.
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final ink = onDark ? Colors.white : t.colorScheme.onSurface;
    return Semantics(
      label: 'Status: $text',
      excludeSemantics: true,
      child: DecoratedBox(
        key: const Key('status_pill'),
        decoration: BoxDecoration(
          color: onDark ? Colors.white.withValues(alpha: 0.16) : t.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(color: onDark ? Colors.white.withValues(alpha: 0.28) : t.colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, gradient: ModeLight.daylight.gradient)),
            const SizedBox(width: 8),
            Flexible(child: Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis, style: t.textTheme.labelMedium?.copyWith(color: ink))),
          ]),
        ),
      ),
    );
  }
}

/// Opens the status sheet. Returns the new status, an empty string to clear it,
/// or null when the person closed the sheet without saving.
Future<String?> showStatusSheet(BuildContext context, {required String current}) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _StatusSheet(current: current),
    );

class _StatusSheet extends StatefulWidget {
  const _StatusSheet({required this.current});
  final String current;

  @override
  State<_StatusSheet> createState() => _StatusSheetState();
}

class _StatusSheetState extends State<_StatusSheet> {
  late final _text = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_text.text.trim());

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.x4 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Your status', style: t.textTheme.headlineSmall),
          const SizedBox(height: Space.x1),
          Text('A short line everyone who sees your profile can read.', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: Space.x4),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _text,
            builder: (context, v, _) => TextField(
              key: const Key('status_field'),
              controller: _text,
              autofocus: false,
              maxLength: kStatusMax,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                hintText: 'What are you up to?',
                suffixIcon: v.text.isEmpty
                    ? null
                    : IconButton(
                        key: const Key('status_clear_text'),
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close),
                        onPressed: _text.clear,
                      ),
              ),
            ),
          ),
          const SizedBox(height: Space.x2),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < kStatusPresets.length; i++)
              ActionChip(
                key: Key('status_preset_$i'),
                label: Text(kStatusPresets[i]),
                onPressed: () => _text.text = kStatusPresets[i],
              ),
          ]),
          const SizedBox(height: Space.x5),
          AppButton(key: const Key('status_save'), label: 'Save status', onPressed: _save),
          if (widget.current.isNotEmpty) ...[
            const SizedBox(height: Space.x2),
            AppButton(key: const Key('status_remove'), label: 'Remove my status', outlined: true, onPressed: () => Navigator.of(context).pop('')),
          ],
        ]),
      ),
    );
  }
}
