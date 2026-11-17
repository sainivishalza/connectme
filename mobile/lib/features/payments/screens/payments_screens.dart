import 'package:material_ui/material_ui.dart';
import '../../../l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/analytics.dart';
import '../../../core/models.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_snack.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/states.dart';
import '../payments_repository.dart';
import '../widgets/tier_card.dart';

/// The server's plan for a tier, or null when it did not send one.
Plan? _planOf(Account a, String tier) => a.plans.where((p) => p.tier == tier).firstOrNull;

/// A calendar day the way the person's device writes it ("Nov 5, 2026"), not
/// as a raw timestamp.
String _day(BuildContext context, DateTime d) => MaterialLocalizations.of(context).formatShortDate(d.toLocal());

/// Subscription tiers.
class SubscriptionScreen extends ConsumerStatefulWidget {
  const SubscriptionScreen({super.key});
  @override
  ConsumerState<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends ConsumerState<SubscriptionScreen> {
  String? _busy;

  @override
  void initState() {
    super.initState();
    ref.read(analyticsProvider).track('paywall_viewed', source: 'plan_screen');
  }

  Future<void> _choose(String tier) async {
    ref.read(analyticsProvider).track('plan_selected', source: 'plan_screen', item: tier);
    setState(() => _busy = tier);
    await guarded(context, () async {
      final url = await ref.read(paymentsRepositoryProvider).subscribe(tier);
      final opened = await ref.read(urlOpenerProvider).open(url);
      if (!opened && mounted) showMessage(context, 'Could not open the checkout page.');
    });
    if (mounted) setState(() => _busy = null);
  }

  /// Opens Stripe's billing portal, where the member can change their card.
  Future<void> _openPortal() async {
    await guarded(context, () async {
      final url = await ref.read(paymentsRepositoryProvider).portal();
      final opened = await ref.read(urlOpenerProvider).open(url);
      if (!opened && mounted) showMessage(context, 'Could not open the billing page.');
    });
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(AppLocalizations.of(context)?.sCancelSubscription2 ?? 'Cancel subscription?'),
        content: const Text('You keep your perks until the end of the billing period.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(AppLocalizations.of(context)?.sKeep ?? 'Keep')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(AppLocalizations.of(context)?.sCancelPlan ?? 'Cancel plan')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final done = await guarded(context, () => ref.read(paymentsRepositoryProvider).cancel());
    if (done && mounted) {
      showMessage(context, 'Cancellation requested');
      ref.invalidate(accountProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final acct = ref.watch(accountProvider);
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context)?.sSubscription ?? 'Subscription')),
      body: acct.when(
        loading: () => const SkeletonList(count: 3),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(accountProvider)),
        data: (a) => RefreshIndicator(
          onRefresh: () async => ref.refresh(accountProvider.future),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (a.paymentIssueUntil != null) _PaymentNotice(until: a.paymentIssueUntil!, canManage: a.canManageBilling),
              if (a.tier.isEmpty && a.trialDaysOffered > 0) _TrialNote(days: a.trialDaysOffered),
              if (a.tier.isNotEmpty && a.endsAt != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(a.cancelsAtEnd ? 'Ends on ${_day(context, a.endsAt!)}' : 'Renews on ${_day(context, a.endsAt!)}', key: const Key('plan_date')),
                ),
              for (final t in tiers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TierCard(
                    info: t,
                    price: _planOf(a, t.id) == null ? null : planPrice(_planOf(a, t.id)!),
                    note: _planOf(a, t.id) == null
                        ? 'Renews every month until you cancel. Cancel any time under Plan.'
                        : renewalNote(_planOf(a, t.id)!, trialDays: a.trialDaysOffered, taxExtra: a.taxExtra),
                    current: a.tier == t.id,
                    busy: _busy == t.id,
                    // Switching plans needs a cancel first (the server refuses a second subscription).
                    onSelect: a.tier.isNotEmpty ? null : () => _choose(t.id),
                  ),
                ),
              if (a.canManageBilling)
                AppButton(
                  key: const Key('manage_billing'),
                  outlined: true,
                  icon: Icons.credit_card,
                  label: 'Manage payment method',
                  onPressed: _openPortal,
                ),
              if (a.tier.isNotEmpty && !a.cancelsAtEnd)
                TextButton(onPressed: _cancel, child: Text(AppLocalizations.of(context)?.sCancelSubscription ?? 'Cancel subscription')),
            ],
          ),
        ),
      ),
    );
  }
}

/// The free trial on offer, and plainly when the card is charged.
class _TrialNote extends StatelessWidget {
  const _TrialNote({required this.days});
  final int days;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        'Try any plan free for $days ${days == 1 ? 'day' : 'days'}. Your card is charged when the trial ends unless you cancel first.',
        key: const Key('trial_note'),
        style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// Shown while a renewal payment is failing: says what happens and by when.
class _PaymentNotice extends StatelessWidget {
  const _PaymentNotice({required this.until, required this.canManage});
  final DateTime until;

  /// Whether the billing portal is available, so the notice can point to it.
  final bool canManage;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      key: const Key('payment_notice'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: t.colorScheme.errorContainer, borderRadius: BorderRadius.circular(Radii.card)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.error_outline, color: t.colorScheme.onErrorContainer),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            "We couldn't take your last payment. You keep your plan until ${_day(context, until)} while the card is retried. "
            '${canManage ? 'Update your card with Manage payment method below' : 'Check your email for a message from Stripe to update your card'}, or cancel below.',
            style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onErrorContainer),
          ),
        ),
      ]),
    );
  }
}

/// Coin shop.
class CoinShopScreen extends ConsumerStatefulWidget {
  const CoinShopScreen({super.key});
  @override
  ConsumerState<CoinShopScreen> createState() => _CoinShopScreenState();
}

class _CoinShopScreenState extends ConsumerState<CoinShopScreen> {
  /// The pack whose checkout is opening: a second tap must not open a second one.
  String? _buying;

  @override
  void initState() {
    super.initState();
    ref.read(analyticsProvider).track('paywall_viewed', source: 'coin_shop');
  }

  @override
  Widget build(BuildContext context) {
    final acct = ref.watch(accountProvider);
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context)?.sCoins ?? 'Coins')),
      body: acct.when(
        loading: () => const SkeletonList(count: 3),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(accountProvider)),
        data: (a) => RefreshIndicator(
          onRefresh: () async => ref.refresh(accountProvider.future),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                decoration: BoxDecoration(gradient: ModeLight.lamplight.gradient, borderRadius: BorderRadius.circular(Radii.card)),
                child: Row(children: [
                  Icon(Icons.monetization_on, size: 34, color: ModeLight.lamplight.ink),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${a.coins} coins', style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: ModeLight.lamplight.ink)),
                      Text('Use coins for Super Likes, boosts and gifts',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ModeLight.lamplight.ink)),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 8),
              Text('One-time purchases. Nothing renews.', key: const Key('coins_note'), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 16),
              for (final p in a.packs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(Radii.card),
                    child: ListTile(
                      key: Key('pack_${p.id}'),
                      contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                      leading: Icon(Icons.monetization_on_outlined, color: ModeLight.lamplight.solid),
                      title: Text('${p.coins} coins', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      trailing: FilledButton(
                        key: Key('buy_${p.id}'),
                        onPressed: _buying == null ? () => _buy(p) : null,
                        style: FilledButton.styleFrom(minimumSize: const Size(84, 42)),
                        child: _buying == p.id ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(p.price),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _buy(CoinPack p) async {
    ref.read(analyticsProvider).track('pack_selected', source: 'coin_shop', item: p.id);
    setState(() => _buying = p.id);
    await guarded(context, () async {
      final url = await ref.read(paymentsRepositoryProvider).buyCoins(p.id);
      await ref.read(urlOpenerProvider).open(url);
    });
    if (mounted) setState(() => _buying = null);
  }
}

/// Gifts received.
class GiftsScreen extends ConsumerWidget {
  const GiftsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gifts = ref.watch(receivedGiftsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context)?.sGiftsReceived ?? 'Gifts received')),
      body: AsyncListView<ReceivedGift>(
        value: gifts,
        onRefresh: () async => ref.refresh(receivedGiftsProvider.future),
        emptyTitle: 'No gifts yet',
        emptyMessage: 'Gifts from your matches show up here.',
        emptyIcon: Icons.card_giftcard,
        itemBuilder: (_, g) => Card(
          child: ListTile(
            leading: const Icon(Icons.card_giftcard),
            title: Text(g.name),
            subtitle: Text('From someone special on ${_day(context, g.createdAt)}'),
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet to choose a gift for a person (used from chat).
Future<void> showGiftShop(BuildContext context, WidgetRef ref, {required String toRef}) {
  return showModalBottomSheet<void>(
    context: context, useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => _GiftSheet(toRef: toRef),
  );
}

class _GiftSheet extends ConsumerStatefulWidget {
  const _GiftSheet({required this.toRef});
  final String toRef;
  @override
  ConsumerState<_GiftSheet> createState() => _GiftSheetState();
}

class _GiftSheetState extends ConsumerState<_GiftSheet> {
  /// True while a gift is being sent: a second tap must not spend coins twice.
  bool _sending = false;

  Future<void> _send(Gift g) async {
    if (_sending) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        key: const Key('gift_confirm'),
        title: Text('Send ${g.name}?'),
        content: Text('It costs ${g.coins} coins.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(AppLocalizations.of(context)?.sNotNow ?? 'Not now')),
          FilledButton(key: const Key('gift_send'), onPressed: () => Navigator.pop(d, true), child: const Text('Send gift')),
        ],
      ),
    );
    if (yes != true || !mounted || _sending) return;
    setState(() => _sending = true);
    final nav = Navigator.of(context);
    final ok = await guarded(context, () => ref.read(paymentsRepositoryProvider).sendGift(
          toRef: widget.toRef,
          giftId: g.id,
          requestId: '${DateTime.now().microsecondsSinceEpoch}-${g.id}',
        ));
    if (ok) {
      ref.invalidate(accountProvider);
      nav.pop();
    } else if (mounted) {
      setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cat = ref.watch(giftCatalogProvider);
    final t = Theme.of(context);
    return SafeArea(
      child: cat.when(
        loading: () => const SizedBox(height: 240, child: SkeletonList(count: 3)),
        error: (e, _) => SizedBox(height: 240, child: ErrorView(error: e, onRetry: () => ref.invalidate(giftCatalogProvider))),
        data: (gifts) => ListView(
          shrinkWrap: true,
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Send a gift', style: t.textTheme.titleLarge)),
            for (final g in gifts)
              ListTile(
                key: Key('gift_${g.id}'),
                enabled: !_sending,
                leading: const Icon(Icons.card_giftcard),
                title: Text(g.name),
                trailing: Text('${g.coins} coins'),
                onTap: () => _send(g),
              ),
          ],
        ),
      ),
    );
  }
}
