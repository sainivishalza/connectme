import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/spacing.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_snack.dart';
import '../../../shared/widgets/brand_hero.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/states.dart';
import '../../discovery/widgets/match_overlay.dart';
import '../../discovery/widgets/profile_card.dart' show RoundAction;
import '../../discovery/widgets/profile_sheet.dart';
import '../../discovery/widgets/profile_tile.dart';
import '../../discovery/widgets/upgrade_offer.dart';
import '../picks_repository.dart';

/// The few people chosen for you today: shared goal, shared interests. Each can
/// be liked or passed here or from their profile. A like goes through exactly
/// the rules and limits of any other like, and a pass is permanent.
class DailyPicksScreen extends ConsumerStatefulWidget {
  const DailyPicksScreen({super.key});

  @override
  ConsumerState<DailyPicksScreen> createState() => _DailyPicksScreenState();
}

class _DailyPicksScreenState extends ConsumerState<DailyPicksScreen> {
  /// Sends a like or a pass for [pick]. Returns true when it went through (so a
  /// profile sheet may close). A like limit offers the plans; any other failure
  /// is shown and the pick stays, so nothing is lost.
  Future<bool> _decide(BuildContext where, Pick pick, String action) async {
    try {
      final r = await ref.read(picksRepositoryProvider).swipe(pick.id, action);
      ref.invalidate(todayPicksProvider);
      if (r.matched && mounted) {
        final page = context;
        Future.microtask(() {
          if (!page.mounted) return;
          showMatchOverlay(page, profile: pick.card, onSayHi: () {
            final id = r.matchId;
            if (id != null) page.go('/chats/$id');
          });
        });
      }
      return true;
    } on ApiException catch (e) {
      final ctx = where.mounted ? where : context;
      if (!ctx.mounted) return false;
      if (e.isPaymentRequired) {
        offerLikeUpgrade(ctx, ref, e.message);
      } else {
        showMessage(ctx, e.message);
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(todayPicksProvider);
    // After a like or a pass the list reloads: keep showing it meanwhile.
    final day = async.value;
    return LightWash(
      strength: 0.3,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(backgroundColor: Colors.transparent, title: const Text("Today's picks")),
        body: day != null
            ? _Content(day: day, onDecide: _decide, onRefresh: () async => ref.refresh(todayPicksProvider.future))
            : async.when(
                loading: () => const Padding(padding: EdgeInsets.fromLTRB(Space.screen, Space.x2, Space.screen, Space.x4), child: Center(child: SkeletonCard())),
                error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(todayPicksProvider)),
                data: (_) => const SizedBox.shrink(),
              ),
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.day, required this.onDecide, required this.onRefresh});
  final PickDay day;
  final Future<bool> Function(BuildContext where, Pick pick, String action) onDecide;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final shown = [for (final p in day.picks) if (p.shown) p];
    final t = Theme.of(context);
    final countdown = Text(
      nextPicksIn(day.nextAt, DateTime.now()),
      key: const Key('picks_countdown'),
      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
    );
    if (shown.isEmpty) return _Empty(hint: day.hint, countdown: countdown);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: const Key('picks_list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Space.screen, Space.x2, Space.screen, Space.x8),
        children: [
          Text('Chosen for you', style: t.textTheme.titleLarge),
          const SizedBox(height: Space.x1),
          Text('People who want what you want and like what you like.', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: Space.x1),
          countdown,
          const SizedBox(height: Space.x4),
          for (final p in shown) _PickCard(pick: p, onDecide: onDecide),
        ],
      ),
    );
  }
}

class _PickCard extends StatelessWidget {
  const _PickCard({required this.pick, required this.onDecide});
  final Pick pick;
  final Future<bool> Function(BuildContext where, Pick pick, String action) onDecide;

  String get _stateLabel => switch (pick.state) {
        'matched' => "It's a match",
        'superliked' => 'You super liked',
        _ => 'You liked',
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x6),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(children: [
            AspectRatio(
              aspectRatio: 4 / 5,
              child: ProfileTile(
                key: Key('pick_${pick.id}'),
                profile: pick.card,
                onTap: () => showProfileSheet(context, pick.card, onDecide: (sheet, action) => onDecide(sheet, pick, action)),
              ),
            ),
            const SizedBox(height: Space.x3),
            if (pick.open)
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                RoundAction(key: Key('pick_pass_${pick.id}'), tooltip: 'Pass', icon: Icons.close, size: 56, onPressed: () => onDecide(context, pick, 'pass')),
                const SizedBox(width: Space.x6),
                RoundAction(key: Key('pick_like_${pick.id}'), tooltip: 'Like', icon: Icons.favorite, size: 56, filled: true, onPressed: () => onDecide(context, pick, 'like')),
              ])
            else
              Container(
                key: Key('pick_state_${pick.id}'),
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  border: Border.all(color: t.colorScheme.outlineVariant),
                ),
                child: Text(_stateLabel, style: t.textTheme.labelLarge),
              ),
          ]),
        ),
      ),
    );
  }
}

/// No picks to show: says why when the member can do something about it.
class _Empty extends StatelessWidget {
  const _Empty({required this.hint, required this.countdown});
  final String? hint;
  final Widget countdown;

  @override
  Widget build(BuildContext context) {
    return switch (hint) {
      'no_goal' => EmptyState(
          key: const Key('picks_empty'),
          icon: Icons.tune,
          title: 'Say what you are looking for',
          message: 'Picks are chosen for what you both want. Add yours to get picks tomorrow.',
          action: FilledButton(key: const Key('picks_set_goal'), onPressed: () => context.push('/profile/about'), child: const Text('Add what I am looking for')),
        ),
      'few_tags' => EmptyState(
          key: const Key('picks_empty'),
          icon: Icons.interests_outlined,
          title: 'Add a few more interests',
          message: 'Picks need at least two interests in common. Add more to your profile to get them.',
          action: FilledButton(key: const Key('picks_add_interests'), onPressed: () => context.push('/profile/edit'), child: const Text('Add interests')),
        ),
      _ => EmptyState(
          key: const Key('picks_empty'),
          icon: Icons.wb_twilight_outlined,
          title: 'No picks right now',
          message: 'We only pick people who want what you want and share at least two interests, so some days there is no one.',
          action: countdown,
        ),
    };
  }
}
