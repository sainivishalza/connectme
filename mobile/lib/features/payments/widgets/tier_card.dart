import 'package:material_ui/material_ui.dart';

import '../../../core/models.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_button.dart';

class TierInfo {
  const TierInfo(this.id, this.name, this.price, this.perks);
  final String id;
  final String name;
  final String price;
  final List<String> perks;
}

/// Display copy for the plans. Prices here are labels only: the amount that is
/// charged is defined by the server.
/// An amount the way a plan card writes it: "$9.99".
String money(int cents, String currency) {
  final amount = (cents / 100).toStringAsFixed(2);
  return currency.toLowerCase() == 'usd' ? '\$$amount' : '$amount ${currency.toUpperCase()}';
}

/// The price line of a plan, from what the server charges.
String planPrice(Plan p) => '${money(p.priceCents, p.currency)}/mo';

/// What a member is agreeing to, in words, before they buy: the price, that it
/// renews, that they can cancel, and any trial or tax. Shown above the button.
String renewalNote(Plan plan, {int trialDays = 0, bool taxExtra = false}) {
  final price = money(plan.priceCents, plan.currency);
  final tax = taxExtra ? ' Tax is added at checkout.' : '';
  if (trialDays > 0) {
    final days = '$trialDays ${trialDays == 1 ? 'day' : 'days'}';
    return 'Free for $days, then $price every month until you cancel. Cancel before the trial ends and you pay nothing.$tax';
  }
  return 'Renews every month at $price until you cancel. Cancel any time under Plan.$tax';
}

const tiers = [
  TierInfo('silver', 'Silver', '\$9.99/mo', ['Unlimited likes', '5 Super Likes a day', 'No ads']),
  TierInfo('gold', 'Gold', '\$19.99/mo',
      ['Everything in Silver', 'See who liked you', '1 free boost a week', 'Invisible mode']),
  TierInfo('platinum', 'Platinum', '\$39.99/mo',
      ['Everything in Gold', 'Priority matching', 'Unlimited boosts', 'VIP badge']),
];

class TierCard extends StatelessWidget {
  const TierCard({super.key, required this.info, required this.current, required this.onSelect, this.busy = false, this.price, this.note});

  final TierInfo info;
  final bool current;
  final VoidCallback? onSelect;
  final bool busy;

  /// The price to show (the server's); falls back to the label in [info].
  final String? price;

  /// Renewal terms, shown above the button.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    // Each plan has its own light: Gold glows warm and is marked as the
    // popular pick, Platinum takes the Incognito violet, Silver stays plain.
    final light = switch (info.id) {
      'gold' => ModeLight.lamplight,
      'platinum' => ModeLight.dusk,
      _ => null,
    };
    final popular = info.id == 'gold';
    final accent = light?.solid ?? cs.onSurfaceVariant;
    final border = current ? cs.primary : (light?.start.withValues(alpha: 0.7) ?? cs.outlineVariant);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.card),
        gradient: light?.wash(t.brightness),
        color: light == null ? cs.surfaceContainerLow : null,
        border: Border.all(color: border, width: current || popular ? 2 : 1.2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The badge drops under the name when the two do not fit side by side.
                Expanded(
                  flex: 3,
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(info.name, style: t.textTheme.titleLarge),
                      if (popular)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(gradient: ModeLight.lamplight.gradient, borderRadius: BorderRadius.circular(Radii.pill)),
                          child: Text('Most popular', style: t.textTheme.labelSmall?.copyWith(color: ModeLight.lamplight.ink, fontWeight: FontWeight.w800)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // The price shrinks before it pushes the name off the card.
                Flexible(
                  flex: 2,
                  child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text(price ?? info.price, style: t.textTheme.titleMedium)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final p in info.perks)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [Icon(Icons.check_circle, size: 18, color: accent), const SizedBox(width: 10), Expanded(child: Text(p))]),
              ),
            const SizedBox(height: 14),
            if (note != null && !current) ...[
              Text(note!, key: Key('note_${info.id}'), style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 10),
            ],
            AppButton(
              key: Key('tier_${info.id}'),
              label: current ? 'Current plan' : 'Choose ${info.name}',
              busy: busy,
              onPressed: current ? null : onSelect,
            ),
          ],
        ),
      ),
    );
  }
}
