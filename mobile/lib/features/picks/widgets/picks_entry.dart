import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/features.dart';
import '../../../core/theme/spacing.dart';
import '../../../core/theme/tokens.dart';

/// A way into today's picks, shown only while the server has the `daily_picks`
/// switch on. A hairline row, not a banner: the picks are one more way to find
/// someone, not an advertisement.
class DailyPicksEntry extends ConsumerWidget {
  const DailyPicksEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.features.allows('daily_picks')) return const SizedBox.shrink();
    final t = Theme.of(context);
    final cs = t.colorScheme;
    // The line under the title is a nicety: at large text sizes it would wrap into
    // many lines and crowd out the list, and the title says it all.
    final large = MediaQuery.textScalerOf(context).scale(1) >= 1.4;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.screen, Space.x2, Space.screen, Space.x2),
      child: Material(
        color: cs.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card), side: BorderSide(color: cs.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const Key('daily_picks_entry'),
          minVerticalPadding: Space.x3,
          leading: Icon(Icons.wb_twilight_outlined, color: cs.onSurface),
          title: Text("Today's picks", style: t.textTheme.titleMedium),
          subtitle: large ? null : Text('A few people who want what you want', key: const Key('daily_picks_entry_note'), style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          trailing: Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
          onTap: () => context.push('/picks'),
        ),
      ),
    );
  }
}
