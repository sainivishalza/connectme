import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/models.dart';
import '../../../core/network/api_client.dart';
import '../../../shared/widgets/app_snack.dart';
import '../../chat/widgets/chat_sheets.dart' show pickReportReason;
import '../discovery_repository.dart';
import 'match_overlay.dart';
import 'profile_card.dart' show RoundAction;
import 'upgrade_offer.dart';

/// Called when the member taps Pass or Like on a profile opened from a list.
/// [sheet] is the profile's own context. Returns true when the swipe was
/// recorded, and the profile then closes.
typedef DecideCallback = Future<bool> Function(BuildContext sheet, String action);

/// Block and Report, at the bottom of every profile the member is shown. Both go
/// by the profile's reference; the server decides what that member may do.
class SafetyRows extends ConsumerWidget {
  const SafetyRows({super.key, required this.profile});
  final PublicProfile profile;

  Future<void> _block(BuildContext context, WidgetRef ref) async {
    final p = profile;
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(p.anonymous ? 'Block this person?' : 'Block ${p.title}?'),
        content: const Text("You won't see each other any more, and any match with them ends."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Block')),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    final ok = await guarded(context, () => ref.read(discoveryRepositoryProvider).block(p.ref));
    if (!ok || !context.mounted) return;
    showMessage(context, 'Blocked');
    ref.invalidate(nearbyProvider);
    Navigator.of(context, rootNavigator: true).pop();
  }

  Future<void> _report(BuildContext context, WidgetRef ref) async {
    final reason = await pickReportReason(context);
    if (reason == null || !context.mounted) return;
    final ok = await guarded(context, () => ref.read(discoveryRepositoryProvider).report(profile.ref, reason));
    if (ok && context.mounted) showMessage(context, 'Thanks. Our team will review this.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final danger = t.colorScheme.error;
    return Column(children: [
      ListTile(
        key: const Key('block_profile'),
        leading: Icon(Icons.block, color: danger),
        title: Text('Block', style: t.textTheme.titleSmall?.copyWith(color: danger)),
        onTap: () => _block(context, ref),
      ),
      ListTile(
        key: const Key('report_profile'),
        leading: Icon(Icons.flag_outlined, color: danger),
        title: Text('Report', style: t.textTheme.titleSmall?.copyWith(color: danger)),
        subtitle: const Text("They won't know you reported them"),
        onTap: () => _report(context, ref),
      ),
    ]);
  }
}

/// Pass and Like, fixed under a profile so they stay in reach while it scrolls.
class DecisionBar extends StatefulWidget {
  const DecisionBar({super.key, required this.onDecide});
  final DecideCallback onDecide;

  @override
  State<DecisionBar> createState() => _DecisionBarState();
}

class _DecisionBarState extends State<DecisionBar> {
  bool _busy = false;

  Future<void> _go(String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    final done = await widget.onDecide(context, action);
    if (!mounted) return;
    if (done) {
      Navigator.of(context, rootNavigator: true).pop();
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return DecoratedBox(
      key: const Key('decision_bar'),
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [surface.withValues(alpha: 0), surface])),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 10, 0, 14),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          RoundAction(key: const Key('pass'), tooltip: 'Pass', icon: Icons.close, size: 56, onPressed: () => _go('pass')),
          const SizedBox(width: 28),
          RoundAction(key: const Key('like'), tooltip: 'Like', icon: Icons.favorite, size: 72, onPressed: () => _go('like'), filled: true),
        ]),
      ),
    );
  }
}

/// What a swipe from a profile in Nearby does: send it, refresh the list, and
/// show a match when there is one. A like limit offers the plans; any other
/// failure is shown, and the profile stays open so nothing is lost.
Future<bool> swipeFromProfile(BuildContext page, BuildContext sheet, WidgetRef ref, PublicProfile p, String action) async {
  try {
    final r = await ref.read(discoveryRepositoryProvider).swipe(p.ref, action);
    ref.invalidate(nearbyProvider);
    if (r.matched && page.mounted) {
      // The profile closes right after this returns; the match opens over the list.
      Future.microtask(() {
        if (!page.mounted) {
          return;
        }
        showMatchOverlay(page, profile: p, onSayHi: () {
          final id = r.matchId;
          if (id != null) {
            page.go('/chats/$id');
          }
        });
      });
    }
    return true;
  } on ApiException catch (e) {
    if (!sheet.mounted) return false;
    if (e.isPaymentRequired) {
      offerLikeUpgrade(sheet, ref, e.message);
    } else {
      showMessage(sheet, e.message);
    }
    return false;
  }
}
