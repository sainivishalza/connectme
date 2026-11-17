import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/analytics.dart';
import '../../../l10n/app_localizations.dart';

/// "You have used today's likes": says why and offers the plans, or lets the
/// member carry on. Shared by the deck and by a profile opened from a list, so
/// the limit is explained the same way wherever it is hit.
void offerLikeUpgrade(BuildContext context, WidgetRef ref, String message) {
  ref.read(analyticsProvider).track('paywall_viewed', source: 'like_limit');
  showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(AppLocalizations.of(context)?.sGetMore ?? 'Get more'),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () {
            ref.read(analyticsProvider).track('upsell_dismissed', source: 'like_limit');
            Navigator.pop(c);
          },
          child: Text(AppLocalizations.of(context)?.sNotNow ?? 'Not now'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(c);
            context.push('/profile/premium');
          },
          child: const Text('See plans'),
        ),
      ],
    ),
  );
}
