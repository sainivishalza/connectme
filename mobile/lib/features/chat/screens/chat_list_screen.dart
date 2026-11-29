import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/spacing.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/avatar.dart';
import '../../../shared/widgets/brand_hero.dart';
import '../../../shared/widgets/reveal.dart';
import '../../../shared/widgets/states.dart';
import '../data/chat_models.dart';
import '../chat_providers.dart';
import '../data/chat_repository.dart';

/// What the list shows: people you have not written to yet, as a row of faces
/// along the top, then the conversations that have started.
sealed class _Row {}

class _NewMatches extends _Row {
  _NewMatches(this.people);
  final List<Conversation> people;
}

class _Heading extends _Row {
  _Heading(this.text);
  final String text;
}

class _Chat extends _Row {
  _Chat(this.c);
  final Conversation c;
}

/// Splits conversations into the rows above. A conversation has "started" when
/// this device holds a message of it ([startedIds]); groups always count as started.
List<Object> chatRows(List<Conversation> all, Set<String> startedIds) {
  bool isNew(Conversation c) => !c.isGroup && !startedIds.contains(c.id);
  final fresh = [for (final c in all) if (isNew(c)) c];
  final started = [for (final c in all) if (!isNew(c)) c];
  return [
    if (fresh.isNotEmpty) _NewMatches(fresh),
    if (fresh.isNotEmpty && started.isNotEmpty) _Heading('Messages'),
    for (final c in started) _Chat(c),
  ];
}

/// "Ends in 8 min" for an anonymous chat that disappears unless both keep it.
String? chatEndsIn(Conversation c, DateTime now) {
  final end = c.randomExpiresAt;
  if (end == null || c.randomKeptByMe) return null;
  final left = end.difference(now);
  if (left.isNegative) return 'Ending';
  if (left.inMinutes < 1) return 'Ends in under a minute';
  if (left.inHours < 1) return 'Ends in ${left.inMinutes} min';
  return 'Ends in ${left.inHours} h';
}

/// The rows of the list, ready to show.
final chatRowsProvider = FutureProvider.autoDispose<List<Object>>((ref) async {
  final all = await ref.watch(conversationsProvider.future);
  final started = await ref.watch(startedChatsProvider.future);
  return chatRows(all, started);
});

class ChatListScreen extends ConsumerWidget {
  const ChatListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(chatRowsProvider);
    final scheme = Theme.of(context).colorScheme;
    return PageSurface(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: Text(AppLocalizations.of(context)?.chatsTitle ?? 'Chats'),
          actions: [
            IconButton(
              key: const Key('search_chats'),
              tooltip: 'Search messages',
              icon: const Icon(Icons.search),
              style: IconButton.styleFrom(
                backgroundColor: scheme.surfaceContainerLow.withValues(alpha: 0.85),
                side: BorderSide(color: scheme.outlineVariant),
                minimumSize: const Size(44, 44),
              ),
              onPressed: () => context.push('/search'),
            ),
            const SizedBox(width: 14),
          ],
        ),
        body: AsyncListView<Object>(
          value: rows,
          // The rows are built from the fetched conversations, so those are what to fetch again.
          onRefresh: () async {
            ref.invalidate(conversationsProvider);
            return ref.refresh(chatRowsProvider.future);
          },
          emptyTitle: 'No conversations yet',
          emptyMessage: 'When you match with someone, your chat appears here.',
          emptyIcon: Icons.chat_bubble_outline,
          emptyAction: AppButton(key: const Key('empty_discover'), label: 'Find someone to meet', icon: Icons.favorite_border, onPressed: () => context.go('/discover')),
          padding: const EdgeInsets.fromLTRB(Space.screen, Space.x2, Space.screen, 96),
          itemBuilder: (context, row) => switch (row) {
            _NewMatches(:final people) => Reveal(child: _NewMatchesStrip(people: people)),
            _Heading(:final text) => Padding(
                padding: const EdgeInsets.only(top: Space.x2),
                child: Text(text, style: Theme.of(context).textTheme.titleMedium),
              ),
            _Chat(:final c) => _ConversationTile(c: c),
            _ => const SizedBox.shrink(),
          },
        ),
      ),
    );
  }
}

/// Faces of people you matched with and have not written to yet: tap one to say hello.
class _NewMatchesStrip extends StatelessWidget {
  const _NewMatchesStrip({required this.people});
  final List<Conversation> people;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(key: const Key('new_matches'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Flexible(child: Text('New matches', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium)),
        const SizedBox(width: Space.x2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: t.colorScheme.secondary, borderRadius: BorderRadius.circular(Radii.pill)),
          child: Text('${people.length}', style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.onSecondary, fontWeight: FontWeight.w600)),
        ),
      ]),
      const SizedBox(height: Space.x3),
      SizedBox(
        height: 74 + MediaQuery.textScalerOf(context).scale(20),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: people.length,
          separatorBuilder: (_, _) => const SizedBox(width: Space.x4),
          itemBuilder: (context, i) {
            final c = people[i];
            return InkWell(
              key: Key('new_match_${c.id}'),
              borderRadius: BorderRadius.circular(Radii.card),
              onTap: () => context.push('/chats/${c.id}?group=0'),
              child: SizedBox(
                // Narrow enough that on a phone the next face peeks in from the edge: a hint to scroll.
                width: 72,
                child: Column(children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: t.colorScheme.secondary),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: t.colorScheme.surface),
                      child: Avatar(name: c.title, photoPath: c.photoPath, anonymous: c.anonymous, radius: 28),
                    ),
                  ),
                  const SizedBox(height: 6),
                  // Shrinks a little rather than cutting a name like "Anonymous" short.
                  FittedBox(fit: BoxFit.scaleDown, child: Text(c.title, maxLines: 1, style: t.textTheme.labelMedium)),
                ]),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: Space.x4),
    ]);
  }
}

/// One conversation: a hairline card with the avatar, the name and the latest
/// line. A chat that ends on its own says when.
class _ConversationTile extends StatelessWidget {
  const _ConversationTile({required this.c});
  final Conversation c;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final ends = chatEndsIn(c, DateTime.now());
    return Container(
      margin: const EdgeInsets.only(bottom: Space.x3),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.card),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: ValueKey(c.id),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          leading: c.isGroup
              ? CircleAvatar(radius: 26, backgroundColor: cs.primaryContainer, child: Icon(Icons.groups, color: cs.onPrimaryContainer))
              : Avatar(name: c.title, photoPath: c.photoPath, anonymous: c.anonymous),
          title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              // Messages are encrypted, so the list has no line of them to show.
              c.subtitle.trim().isNotEmpty ? c.subtitle : (c.isGroup ? 'Open the group chat' : 'Open to read your messages'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          trailing: ends == null
              ? Icon(Icons.chevron_right, color: cs.onSurfaceVariant)
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 96),
                  child: Container(
                    key: const Key('chat_ends'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: cs.errorContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(Radii.card)),
                    child: Text(ends, textAlign: TextAlign.center, style: t.textTheme.labelSmall?.copyWith(color: cs.onSurface)),
                  ),
                ),
          onTap: () => context.push('/chats/${c.id}?group=${c.isGroup ? 1 : 0}'),
        ),
      ),
    );
  }
}
