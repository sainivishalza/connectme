import 'package:material_ui/material_ui.dart';
import '../../../core/theme/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/features.dart';
import '../../../shared/widgets/brand_hero.dart';
import '../../../shared/widgets/reveal.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../core/models.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/app_snack.dart';
import '../../../shared/widgets/avatar.dart';
import '../../../shared/widgets/states.dart';
import '../../auth/auth_controller.dart';
import '../../payments/payments_repository.dart';
import '../profile_repository.dart';
import '../visitors_repository.dart';
import '../widgets/completeness_card.dart';
import '../../../shared/widgets/pill_tabs.dart';
import '../../../shared/widgets/settings_kit.dart';
import '../widgets/mode_switch.dart';
import '../widgets/status.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> with SingleTickerProviderStateMixin {
  bool _busy = false;

  /// Profile, Privacy, Account: the page keeps one scroll and shows one part at a time.
  late final TabController _tabs = TabController(length: 3, vsync: this)..addListener(() {
      if (mounted) setState(() {});
    });

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _setMode(String mode) async {
    setState(() => _busy = true);
    await guarded(context, () async {
      await ref.read(profileRepositoryProvider).setMode(mode);
      ref.invalidate(meProvider);
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _editStatus(OwnProfile p) async {
    final next = await showStatusSheet(context, current: p.mood);
    if (next == null || next == p.mood || !mounted) return;
    await guarded(context, () async {
      await ref.read(profileRepositoryProvider).update({'mood': next});
      ref.invalidate(meProvider);
    });
  }

  Future<void> _setInvisible(bool on) async {
    await guarded(context, () async {
      await ref.read(profileRepositoryProvider).setInvisible(on);
      ref.invalidate(meProvider);
    });
  }

  Future<void> _setShowLastSeen(bool on) async {
    await guarded(context, () async {
      await ref.read(profileRepositoryProvider).setShowLastSeen(on);
      ref.invalidate(meProvider);
    });
  }

  Future<void> _setShowJoined(bool on) async {
    await guarded(context, () async {
      await ref.read(profileRepositoryProvider).setShowJoined(on);
      ref.invalidate(meProvider);
    });
  }

  Future<void> _setShowVisits(bool on) async {
    await guarded(context, () async {
      await ref.read(visitorsRepositoryProvider).setShow(on);
      ref.invalidate(meProvider);
    });
  }

  Future<void> _export(BuildContext context) async {
    String? text;
    await guarded(context, () async => text = await ref.read(profileRepositoryProvider).exportData());
    if (text == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(AppLocalizations.of(context)?.sYourData ?? 'Your data'),
        content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: SelectableText(text!))),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text!));
              if (c.mounted) Navigator.pop(c);
            },
            child: Text(AppLocalizations.of(context)?.sCopy ?? 'Copy'),
          ),
          TextButton(onPressed: () => Navigator.pop(c), child: Text(AppLocalizations.of(context)?.sClose ?? 'Close')),
        ],
      ),
    );
  }

  Future<void> _changePassword(BuildContext context) async {
    final cur = TextEditingController();
    final next = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(AppLocalizations.of(context)?.sChangePassword ?? 'Change password'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Other devices will be signed out.'),
            TextField(
                key: const Key('current_password'),
                controller: cur,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Current password'),
                onChanged: (_) => set(() {})),
            TextField(
                key: const Key('new_password'),
                controller: next,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password (12+ characters)'),
                onChanged: (_) => set(() {})),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(AppLocalizations.of(context)?.sCancel ?? 'Cancel')),
            TextButton(
              key: const Key('change_password_go'),
              onPressed: cur.text.isNotEmpty && next.text.length >= 12 ? () => Navigator.pop(c, true) : null,
              child: Text(AppLocalizations.of(context)?.sChange ?? 'Change'),
            ),
          ],
        ),
      ),
    );
    final current = cur.text, updated = next.text;
    // Dispose after the dialog has finished animating closed, not while its text fields still listen.
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      cur.dispose();
      next.dispose();
    });
    if (go != true || !context.mounted) return;
    final ok = await guarded(context, () => ref.read(authControllerProvider.notifier).changePassword(current, updated));
    if (ok && context.mounted) showMessage(context, 'Password changed. Other devices were signed out.');
  }

  Future<void> _erase(BuildContext context) async {
    final pw = TextEditingController();
    final word = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(AppLocalizations.of(context)?.sDeleteYourAccount ?? 'Delete your account?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('This cannot be undone. Your profile, photos, matches and chats are permanently deleted and '
                  'any subscription is cancelled. Chat history on this device is erased too.'),
              const SizedBox(height: 12),
              TextField(
                  key: const Key('erase_password'),
                  controller: pw,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                  onChanged: (_) => set(() {})),
              TextField(
                  key: const Key('erase_confirm'),
                  controller: word,
                  decoration: const InputDecoration(labelText: 'Type DELETE to confirm'),
                  onChanged: (_) => set(() {})),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(AppLocalizations.of(context)?.sCancel ?? 'Cancel')),
            TextButton(
              key: const Key('erase_go'),
              onPressed: pw.text.isNotEmpty && word.text == 'DELETE' ? () => Navigator.pop(c, true) : null,
              child: Text('Delete forever', style: TextStyle(color: Theme.of(c).colorScheme.error)),
            ),
          ],
        ),
      ),
    );
    final password = pw.text;
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      pw.dispose();
      word.dispose();
    });
    if (go != true || !context.mounted) return;
    // On success the router sends the user to the login screen.
    await guarded(context, () => ref.read(authControllerProvider.notifier).eraseAccount(password));
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final scheme = Theme.of(context).colorScheme;
    return LightWash(
      strength: 0.3,
      tone: me.asData == null ? null : ModeLight.of(me.asData!.value.mode),
      child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(AppLocalizations.of(context)?.navProfile ?? 'Profile'), actions: [
        IconButton(
          key: const Key('edit_profile'),
          tooltip: 'Edit',
          icon: const Icon(Icons.edit_outlined),
          style: IconButton.styleFrom(
            backgroundColor: scheme.surfaceContainerLow.withValues(alpha: 0.85),
            side: BorderSide(color: scheme.outlineVariant),
            minimumSize: const Size(44, 44),
          ),
          onPressed: () => context.push('/profile/edit'),
        ),
        const SizedBox(width: 14),
      ]),
      body: me.when(
        loading: () => const _ProfileSkeleton(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(meProvider)),
        data: (p) => RefreshIndicator(
          onRefresh: () async => ref.refresh(meProvider.future),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Reveal(child: _Header(p: p, onStatus: () => _editStatus(p))),
              const SizedBox(height: 12),
              const Reveal(index: 1, child: _QuickFacts()),
              const SizedBox(height: 12),
              Reveal(index: 2, child: CompletenessCard(completeness: p.completeness)),
              const SizedBox(height: 8),
              Reveal(index: 3, child: _ProfileTabs(controller: _tabs)),
              const SizedBox(height: 4),
              if (_tabs.index == 0) ...[
              const _SectionTitle('Your profile'),
              SettingsGroup(indent: 60, children: [
                ListTile(
                  key: const Key('about_you'),
                  leading: const Icon(Icons.tune),
                  title: Text(AppLocalizations.of(context)?.profileAboutYou ?? 'About you'),
                  subtitle: Text(p.details.goal.isEmpty ? 'What you are looking for and how you live' : (DetailLabels.goal[p.details.goal] ?? '')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/profile/about'),
                ),
                ListTile(
                  key: const Key('your_prompts'),
                  leading: const Icon(Icons.chat_bubble_outline),
                  title: Text(AppLocalizations.of(context)?.profilePrompts ?? 'Your prompts'),
                  subtitle: Text(p.prompts.isEmpty ? 'Give people something to talk about' : '${p.prompts.length} answered'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/profile/prompts'),
                ),
                ListTile(
                  key: const Key('verify_id'),
                  leading: Icon(p.idVerified ? Icons.verified : Icons.badge_outlined),
                  title: Text(p.idVerified ? 'ID verified' : 'Verify with ID'),
                  subtitle: Text(p.idVerified ? 'Your ID has been checked' : 'Send a photo ID and a selfie'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/profile/verify-id'),
                ),
                ListTile(
                  key: const Key('quiz'),
                  leading: const Icon(Icons.psychology_alt_outlined),
                  title: Text(AppLocalizations.of(context)?.profileQuiz ?? 'Compatibility quiz'),
                  subtitle: const Text('See how well you match before you see a photo'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/profile/quiz'),
                ),
              ]),
              const _SectionTitle('Who can see you'),
              ModeSwitch(mode: p.mode, busy: _busy, onChanged: _setMode),
              const SizedBox(height: 12),
              SettingsGroup(indent: 60, children: [
                SwitchListTile(
                  key: const Key('invisible'),
                  title: Text(AppLocalizations.of(context)?.sInvisibleMode ?? 'Invisible mode'),
                  subtitle: const Text('Hide from nearby and hotel discovery (Gold)'),
                  value: p.invisible,
                  onChanged: _setInvisible,
                ),
              ]),
              ],
              if (_tabs.index == 1) ...[
              const _SectionTitle('Privacy and safety'),
              SettingsGroup(indent: 60, children: [
                ListTile(
                  key: const Key('safety'),
                  leading: const Icon(Icons.shield_outlined),
                  title: Text(AppLocalizations.of(context)?.profileSafety ?? 'Safety center'),
                  subtitle: const Text('Date plans, people you trust, tips'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/safety'),
                ),
                ListTile(
                  key: const Key('chat_privacy'),
                  leading: const Icon(Icons.visibility_off_outlined),
                  title: const Text('Chat privacy'),
                  subtitle: const Text('Read receipts and typing indicator'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/settings/chat-privacy'),
                ),
                SwitchListTile(
                  key: const Key('show_last_seen'),
                  secondary: const Icon(Icons.schedule_outlined),
                  title: const Text('Show when you were last active'),
                  subtitle: const Text('People see Active today or Active this week on your profile. If you turn this off, you will not see it on theirs either.'),
                  value: p.showLastSeen,
                  onChanged: _setShowLastSeen,
                ),
                SwitchListTile(
                  key: const Key('show_joined'),
                  secondary: const Icon(Icons.event_outlined),
                  title: const Text('Show the month you joined'),
                  subtitle: const Text('Your profile says Member since and the month. Never the day.'),
                  value: p.showJoined,
                  onChanged: _setShowJoined,
                ),
                SwitchListTile(
                  key: const Key('show_visits'),
                  secondary: const Icon(Icons.visibility_outlined),
                  title: const Text('Show profile visits'),
                  subtitle: const Text('Let people see that you opened their profile, and see who visited yours. It works both ways, and anonymous members never appear. Turning it off means the visits recorded about you are deleted.'),
                  value: p.showVisits,
                  onChanged: _setShowVisits,
                ),
                ListTile(
                  key: const Key('visitors'),
                  leading: const Icon(Icons.people_alt_outlined),
                  title: const Text('Visitors'),
                  subtitle: const Text('People who opened your profile'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/profile/visitors'),
                ),
                ListTile(
                  key: const Key('app_lock'),
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('App lock'),
                  subtitle: const Text('Ask for a PIN when you open the app'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/settings/app-lock'),
                ),
                ListTile(
                  key: const Key('change_password'),
                  leading: const Icon(Icons.password),
                  title: Text(AppLocalizations.of(context)?.sChangePassword ?? 'Change password'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _changePassword(context),
                ),
                ListTile(
                  key: const Key('activity'),
                  leading: const Icon(Icons.history),
                  title: const Text('Sign-in activity'),
                  subtitle: const Text('Recent sign-ins and password changes'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/settings/activity'),
                ),
                ListTile(
                  key: const Key('export_data'),
                  leading: const Icon(Icons.download_outlined),
                  title: Text(AppLocalizations.of(context)?.sDownloadMyData ?? 'Download my data'),
                  subtitle: const Text('Everything we hold about you'),
                  onTap: () => _export(context),
                ),
              ]),
              ],
              if (_tabs.index == 2) ...[
              const _SectionTitle('Account'),
              SettingsGroup(indent: 60, children: [
                _AccountTiles(),
                if (ref.features.allows('levels'))
                ListTile(
                  key: const Key('levels'),
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: Text(AppLocalizations.of(context)?.profileLevels ?? 'Levels and leaderboards'),
                  subtitle: const Text('Charm, Supporter and who is on top'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/profile/levels'),
                ),
                if (ref.features.allows('follows'))
                ListTile(
                  key: const Key('following'),
                  leading: const Icon(Icons.people_outline),
                  title: Text(AppLocalizations.of(context)?.profileFollowing ?? 'Following'),
                  subtitle: const Text('People you follow and your followers'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/profile/following'),
                ),
              ]),
              const _SectionTitle('App'),
              SettingsGroup(indent: 60, children: [
                ListTile(
                  key: const Key('notifications'),
                  leading: const Icon(Icons.notifications_outlined),
                  title: Text(AppLocalizations.of(context)?.profileNotifications ?? 'Notifications'),
                  subtitle: const Text('Messages, matches, calls'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/settings/notifications'),
                ),
                ListTile(
                  key: const Key('appearance'),
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('Appearance'),
                  subtitle: const Text('Dark mode, text size, reduce motion'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/settings/appearance'),
                ),
              ]),
              if (ref.features.allows('investors')) ...[
                const _SectionTitle('About ConnectMe'),
                SettingsGroup(indent: 60, children: [
                  ListTile(
                    key: const Key('invest'),
                    leading: const Icon(Icons.trending_up),
                    title: Text(AppLocalizations.of(context)?.profileInvest ?? 'Invest in ConnectMe'),
                    subtitle: const Text('See who owns the app and pledge to become a partner'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/invest'),
                  ),
                ]),
              ],
              const SizedBox(height: 20),
              SettingsGroup(indent: 60, children: [
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: Text(AppLocalizations.of(context)?.profileSignOut ?? 'Sign out'),
                  onTap: () => ref.read(authControllerProvider.notifier).logout(),
                ),
                ListTile(
                  key: const Key('logout_everywhere'),
                  leading: const Icon(Icons.devices_other),
                  title: Text(AppLocalizations.of(context)?.sSignOutOfAllDevices ?? 'Sign out of all devices'),
                  onTap: () => guarded(context, () => ref.read(authControllerProvider.notifier).logoutEverywhere()),
                ),
                ListTile(
                  key: const Key('delete_account'),
                  leading: Icon(Icons.delete_forever_outlined, color: Theme.of(context).colorScheme.error),
                  title: Text('Delete my account', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  subtitle: const Text('Permanent. Removes your profile, matches and chats.'),
                  onTap: () => _erase(context),
                ),
              ]),
              ],
            ],
          ),
        ),
      ),
    ));
  }
}

/// The three parts of the page.
class _ProfileTabs extends StatelessWidget {
  const _ProfileTabs({required this.controller});
  final TabController controller;

  @override
  Widget build(BuildContext context) => PillTabBar(
        controller: controller,
        tabs: const [
          Tab(key: Key('tab_profile'), text: 'Profile'),
          Tab(key: Key('tab_privacy'), text: 'Privacy'),
          Tab(key: Key('tab_account'), text: 'Account'),
        ],
      );
}

/// Plan and coins at a glance, each a tap away from its screen.
class _QuickFacts extends ConsumerWidget {
  const _QuickFacts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final acct = ref.watch(accountProvider).asData?.value;
    final tier = acct == null || acct.tier.isEmpty ? 'Free' : '${acct.tier[0].toUpperCase()}${acct.tier.substring(1)}';
    return Row(children: [
      Expanded(child: _Fact(key: const Key('quick_plan'), icon: Icons.workspace_premium_outlined, label: 'Plan', value: tier, onTap: () => context.push('/profile/premium'))),
      const SizedBox(width: 10),
      Expanded(child: _Fact(key: const Key('quick_coins'), icon: Icons.monetization_on_outlined, label: 'Coins', value: acct == null ? '-' : '${acct.coins}', onTap: () => context.push('/profile/coins'))),
    ]);
  }
}

class _Fact extends StatelessWidget {
  const _Fact({super.key, required this.icon, required this.label, required this.value, required this.onTap});
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Semantics(
      button: true,
      label: '$label, $value',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.card),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: t.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(Radii.card),
            border: Border.all(color: t.colorScheme.outlineVariant),
          ),
          child: Row(children: [
            Icon(icon, size: 22, color: t.colorScheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// What the page looks like while it loads: the header and a few rows.
class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
        key: const Key('profile_skeleton'),
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const Row(children: [
            Skeleton(circle: true, height: 80),
            SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Skeleton(width: 160, height: 24),
                SizedBox(height: 10),
                Skeleton(width: 110, height: 14),
              ]),
            ),
          ]),
          const SizedBox(height: 20),
          const Row(children: [
            Expanded(child: Skeleton(height: 56, radius: 16)),
            SizedBox(width: 10),
            Expanded(child: Skeleton(height: 56, radius: 16)),
          ]),
          for (var i = 0; i < 3; i++) const SkeletonRow(),
        ],
      );
}

class _Header extends StatelessWidget {
  const _Header({required this.p, required this.onStatus});
  final OwnProfile p;
  final VoidCallback onStatus;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final light = ModeLight.of(p.mode);
    return Container(
      key: const Key('profile_header'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: light.wash(t.brightness),
        borderRadius: BorderRadius.circular(Radii.hero),
        border: Border.all(color: light.solid.withValues(alpha: 0.18)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(
          children: [
            Avatar(name: p.displayName, photoPath: p.photos.isEmpty ? null : p.photos.first.path, radius: 44, mode: p.mode),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.displayName.isEmpty ? 'Add your name' : p.displayName, style: t.textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    Chip(label: Text('${p.age} years'), visualDensity: VisualDensity.compact),
                    Chip(
                      key: const Key('mode_chip'),
                      avatar: Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, gradient: light.gradient)),
                      label: Text(light.label),
                      visualDensity: VisualDensity.compact,
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
        // The status gets the whole width of the card, so a full line is not cut short.
        const SizedBox(height: 10),
        _StatusLine(status: p.mood, onTap: onStatus),
        if (!p.emailVerified)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Email not verified', style: TextStyle(color: t.colorScheme.error)),
          ),
      ]),
    );
  }
}

/// Your status on your own profile: tap it to change it. Empty, it invites you to set one.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status, required this.onTap});
  final String status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final empty = status.isEmpty;
    return Semantics(
      button: true,
      label: empty ? 'Set a status' : 'Your status: $status. Tap to change',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('status_chip'),
        borderRadius: BorderRadius.circular(Radii.pill),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Align(
            alignment: Alignment.centerLeft,
            child: empty
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.add_circle_outline, size: 18, color: t.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Flexible(child: Text('Set a status', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant))),
                  ])
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(child: StatusPill(text: status, maxLines: 2)),
                    const SizedBox(width: 6),
                    Icon(Icons.edit_outlined, size: 14, color: t.colorScheme.onSurfaceVariant),
                  ]),
          ),
        ),
      ),
    );
  }
}

class _AccountTiles extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final acct = ref.watch(accountProvider);
    final coins = acct.maybeWhen(data: (a) => '${a.coins} coins', orElse: () => '');
    final tier = acct.maybeWhen(data: (a) => a.tier.isEmpty ? 'Free plan' : '${a.tier[0].toUpperCase()}${a.tier.substring(1)} plan', orElse: () => '');
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.workspace_premium_outlined),
          title: Text(AppLocalizations.of(context)?.sSubscription ?? 'Subscription'),
          subtitle: Text(tier),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/profile/premium'),
        ),
        _hairline(context),
        ListTile(
          leading: const Icon(Icons.monetization_on_outlined),
          title: Text(AppLocalizations.of(context)?.sCoins ?? 'Coins'),
          subtitle: Text(coins),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/profile/coins'),
        ),
        _hairline(context),
        ListTile(
          leading: const Icon(Icons.card_giftcard),
          title: Text(AppLocalizations.of(context)?.sGiftsReceived ?? 'Gifts received'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/profile/gifts'),
        ),
      ],
    );
  }
}

/// A heading above a group of rows.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );
}

Widget _hairline(BuildContext context) => settingsHairline(context, indent: 60);
