import 'package:material_ui/material_ui.dart';

import '../data/chat_models.dart';

/// The message pinned at the top of a chat. Tapping it jumps to the message;
/// the close button takes the pin off for both people.
class PinBar extends StatelessWidget {
  const PinBar({super.key, required this.message, required this.excerpt, required this.onTap, required this.onClose});
  final ChatMessage message;
  final String excerpt;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Material(
      key: const Key('pin_bar'),
      color: t.colorScheme.surfaceContainerLow,
      shape: Border(bottom: BorderSide(color: t.colorScheme.outlineVariant)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: Row(
            children: [
              Icon(Icons.push_pin, size: 18, color: t.colorScheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  excerpt.isEmpty ? 'Pinned message' : excerpt,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
              IconButton(key: const Key('pin_close'), tooltip: 'Unpin', visualDensity: VisualDensity.compact, onPressed: onClose, icon: const Icon(Icons.close, size: 18)),
            ],
          ),
        ),
      ),
    );
  }
}
