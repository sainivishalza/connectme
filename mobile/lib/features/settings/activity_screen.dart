import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/json.dart';
import '../../core/providers.dart';
import '../../core/theme/spacing.dart';
import '../../shared/widgets/settings_kit.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/states.dart';

/// One thing that happened to the member's account: a sign-in, a wrong password,
/// a password change.
class SignInEvent {
  const SignInEvent({required this.event, required this.reason, required this.network, required this.at});
  final String event;
  final String reason;

  /// A coarse network such as "203.0.113.0/24", never a full address.
  final String network;
  final DateTime at;

  factory SignInEvent.fromJson(Map<String, dynamic> j) => SignInEvent(
        event: jsonString(j['event']),
        reason: jsonString(j['reason']),
        network: jsonString(j['network']),
        at: DateTime.tryParse(jsonString(j['at']))?.toLocal() ?? DateTime.now(),
      );
}

final signInActivityProvider = FutureProvider.autoDispose<List<SignInEvent>>((ref) async {
  final m = await ref.watch(apiClientProvider).getMap('/auth/activity');
  return listOf(m['events'], SignInEvent.fromJson);
});

/// How an event reads to the member, and whether it should catch their eye.
({String title, IconData icon, bool warning}) describeEvent(SignInEvent e) => switch (e.event) {
      'login_ok' => (title: 'Signed in', icon: Icons.login, warning: false),
      'login_failed' => (
          title: e.reason == 'banned' ? 'A sign-in was refused' : 'Someone entered the wrong password',
          icon: Icons.gpp_maybe_outlined,
          warning: true,
        ),
      'password_changed' => (title: 'Password changed', icon: Icons.password, warning: false),
      'password_change_failed' => (title: 'Wrong current password when changing the password', icon: Icons.gpp_maybe_outlined, warning: true),
      'password_reset' => (title: 'Password reset with an e-mail link', icon: Icons.mark_email_read_outlined, warning: false),
      'token_reuse' => (title: 'A used sign-in was replayed, so that device was signed out', icon: Icons.warning_amber_outlined, warning: true),
      'logout_all' => (title: 'Signed out everywhere', icon: Icons.logout, warning: false),
      _ => (title: 'Account activity', icon: Icons.history, warning: false),
    };

/// "Today, 14:30", "Yesterday, 09:05" or a short date and time.
String whenText(BuildContext context, DateTime at, {DateTime? now}) {
  final l = MaterialLocalizations.of(context);
  final n = now ?? DateTime.now();
  final time = l.formatTimeOfDay(TimeOfDay.fromDateTime(at));
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(at.year, at.month, at.day);
  if (day == today) return 'Today, $time';
  if (day == today.subtract(const Duration(days: 1))) return 'Yesterday, $time';
  return '${l.formatShortDate(at)}, $time';
}

/// The member's own recent sign-ins and password changes, so they can spot
/// someone else getting in.
class ActivityScreen extends ConsumerWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = ref.watch(signInActivityProvider);
    return SettingsPage(
      title: 'Sign-in activity',
      body: events.when(
        loading: () => const SkeletonList(count: 5),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(signInActivityProvider)),
        data: (list) => RefreshIndicator(
          onRefresh: () async => ref.refresh(signInActivityProvider.future),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(Space.screen, Space.x2, Space.screen, Space.x10),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: Space.x3),
                child: Text(
                  "Recent sign-ins and password changes on your account. If something here isn't you, change your password and sign out everywhere from Profile.",
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
              if (list.isEmpty)
                const SizedBox(height: 320, child: EmptyState(key: Key('activity_empty'), icon: Icons.history, title: 'Nothing yet', message: 'Sign-ins and password changes will show up here.'))
              else
                SettingsGroup(indent: 60, children: [for (var i = 0; i < list.length; i++) _EventRow(key: Key('activity_$i'), event: list[i])]),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({super.key, required this.event});
  final SignInEvent event;

  @override
  Widget build(BuildContext context) {
    final d = describeEvent(event);
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(d.icon, color: d.warning ? cs.error : null),
      title: Text(d.title),
      subtitle: Text(event.network.isEmpty ? whenText(context, event.at) : '${whenText(context, event.at)} · network ${event.network}'),
    );
  }
}
