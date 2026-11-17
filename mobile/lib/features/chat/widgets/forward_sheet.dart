import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/chat_models.dart';
import '../data/chat_repository.dart';

/// Lists your other conversations and returns the one picked, so a message can
/// be passed on to it. The conversation it came from is left out.
Future<Conversation?> showForwardSheet(BuildContext context, {required String excludeId}) =>
    showModalBottomSheet<Conversation>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ForwardList(excludeId: excludeId),
    );

class _ForwardList extends ConsumerWidget {
  const _ForwardList({required this.excludeId});
  final String excludeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final convs = ref.watch(conversationsProvider);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(alignment: Alignment.centerLeft, child: Text('Forward to', style: Theme.of(context).textTheme.titleLarge)),
            ),
            Flexible(
              child: convs.when(
                loading: () => const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
                error: (_, _) => const Padding(padding: EdgeInsets.all(24), child: Text("Couldn't load your chats.")),
                data: (list) {
                  final others = [for (final c in list) if (c.id != excludeId) c];
                  if (others.isEmpty) return const Padding(padding: EdgeInsets.all(24), child: Text('You have no other chats yet.'));
                  return ListView(
                    shrinkWrap: true,
                    children: [
                      for (final c in others)
                        ListTile(
                          key: Key('forward_${c.id}'),
                          leading: CircleAvatar(child: Icon(c.isGroup ? Icons.groups_2_outlined : Icons.person_outline)),
                          title: Text(c.title),
                          onTap: () => Navigator.pop(context, c),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
