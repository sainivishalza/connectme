import 'package:flutter/material.dart';
import '../../../l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/models.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_snack.dart';
import '../../../shared/widgets/pill_tabs.dart';
import '../../../shared/widgets/states.dart';
import '../groups_repository.dart';
import '../widgets/group_card.dart';

/// "Groups" tab: my groups, invitations and my matched group dates.
class GroupsScreen extends ConsumerWidget {
  const GroupsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(AppLocalizations.of(context)?.sGroupDates ?? 'Group dates'),
          bottom: const PillTabBar(tabs: [Tab(text: 'My groups'), Tab(text: 'Invites'), Tab(text: 'Matches')]),
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('new_group'),
          onPressed: () => context.push('/groups/new'),
          icon: const Icon(Icons.add),
          label: Text(AppLocalizations.of(context)?.sNewGroup ?? 'New group'),
        ),
        body: const TabBarView(children: [_MyGroups(), _Invites(), _Matches()]),
      ),
    );
  }
}

class _MyGroups extends ConsumerWidget {
  const _MyGroups();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(myGroupsProvider);
    return AsyncListView<Group>(
      value: groups,
      onRefresh: () async => ref.refresh(myGroupsProvider.future),
      emptyTitle: 'No groups yet',
      emptyMessage: 'Create a double date (2 people) or a group date (up to 6) and invite friends.',
      emptyIcon: Icons.groups_outlined,
      emptyAction: AppButton(key: const Key('empty_new_group'), label: 'Plan a group date', icon: Icons.add, onPressed: () => context.push('/groups/new')),
      // Room under the last card, so the New group button never sits on top of it.
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemBuilder: (c, g) => GroupCard(group: g, onTap: () => c.push('/groups/${g.id}')),
    );
  }
}

class _Invites extends ConsumerWidget {
  const _Invites();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inv = ref.watch(groupInvitesProvider);
    return AsyncListView<GroupInvite>(
      value: inv,
      onRefresh: () async => ref.refresh(groupInvitesProvider.future),
      emptyTitle: 'No invitations',
      emptyMessage: 'When a friend invites you to a group, it shows up here.',
      emptyIcon: Icons.mail_outline,
      itemBuilder: (c, i) => _InviteCard(
        invite: i,
        onJoin: () => _respond(c, ref, i, true),
        onDecline: () => _respond(c, ref, i, false),
      ),
    );
  }

  Future<void> _respond(BuildContext c, WidgetRef ref, GroupInvite i, bool accept) async {
    final ok = await guarded(c, () => ref.read(groupsRepositoryProvider).respond(i.id, accept: accept));
    if (!ok) return;
    ref.invalidate(groupInvitesProvider);
    ref.invalidate(myGroupsProvider);
  }
}

class _Matches extends ConsumerWidget {
  const _Matches();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ms = ref.watch(groupMatchesProvider);
    return AsyncListView<GroupMatch>(
      value: ms,
      onRefresh: () async => ref.refresh(groupMatchesProvider.future),
      emptyTitle: 'No group matches yet',
      emptyMessage: 'Open one of your complete groups and browse groups nearby.',
      emptyIcon: Icons.celebration_outlined,
      itemBuilder: (c, m) => GroupCard(
        group: m.other,
        trailing: IconButton(
          tooltip: 'Open chat',
          icon: const Icon(Icons.chat_bubble_outline),
          onPressed: () => c.push('/chats/${m.id}?group=1'),
        ),
        onTap: () => c.push('/groups/${m.myGroupId}'),
      ),
    );
  }
}

/// An invitation: who is asking, for what, and the two things you can do.
class _InviteCard extends StatelessWidget {
  const _InviteCard({required this.invite, required this.onJoin, required this.onDecline});
  final GroupInvite invite;
  final VoidCallback onJoin;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final i = invite;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: t.colorScheme.secondaryContainer, shape: BoxShape.circle),
              child: Icon(GroupCard.iconFor(i.activity), color: t.colorScheme.onSecondaryContainer),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i.groupName, style: t.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text('${i.type == 'double' ? 'Double date' : 'Group date'}, ${i.activity.replaceAll('_', ' ')}', style: t.textTheme.bodySmall),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: OutlinedButton(key: Key('decline_${i.id}'), onPressed: onDecline, child: const Text('Decline')),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                key: Key('accept_${i.id}'),
                onPressed: onJoin,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Join'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
