import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/states.dart';
import '../chat_controller.dart';
import '../data/chat_models.dart';
import '../data/chat_stars.dart';

/// The messages you starred in this chat, newest first. Tapping one goes back
/// to the chat and jumps to it.
class StarredScreen extends ConsumerWidget {
  const StarredScreen({super.key, required this.convId, this.group = false});
  final String convId;
  final bool group;

  static String label(ChatMessage m) => switch (m.kind) {
        MsgKind.image => 'Photo',
        MsgKind.video => 'Video',
        MsgKind.voice => 'Voice note',
        _ => ChatController.excerpt(m).isEmpty ? 'Message' : ChatController.excerpt(m),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stars = ref.watch(chatStarsProvider(convId)).value ?? const <String>{};
    final chat = ref.watch(chatControllerProvider((id: convId, group: group)));
    final msgs = [for (final m in (chat.value?.visible(DateTime.now()) ?? const <ChatMessage>[]).reversed) if (stars.contains(m.id)) m];
    return Scaffold(
      appBar: AppBar(title: const Text('Starred messages')),
      body: msgs.isEmpty
          ? const EmptyState(
              key: Key('starred_empty'),
              icon: Icons.star_outline,
              title: 'Nothing starred yet',
              message: 'Press and hold a message, then choose Star.',
            )
          : ListView.separated(
              itemCount: msgs.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final m = msgs[i];
                return ListTile(
                  key: Key('starred_${m.id}'),
                  leading: Icon(Icons.star, color: Theme.of(context).colorScheme.tertiary),
                  title: Text(label(m), maxLines: 3, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${m.fromMe ? 'You' : 'Them'} · ${_when(m.createdAt)}'),
                  trailing: IconButton(
                    key: Key('unstar_${m.id}'),
                    tooltip: 'Remove star',
                    icon: const Icon(Icons.close),
                    onPressed: () => ref.read(chatStarsProvider(convId).notifier).toggle(m.id),
                  ),
                  onTap: () => Navigator.of(context).pop(m.id),
                );
              },
            ),
    );
  }

  static String _when(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
