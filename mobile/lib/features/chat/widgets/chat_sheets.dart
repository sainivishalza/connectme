import 'package:material_ui/material_ui.dart';

/// Disappearing-message choices, in seconds (must match the server's allowed set).
const burnOptions = {
  0: 'Off',
  5: '5 seconds',
  30: '30 seconds',
  300: '5 minutes',
  3600: '1 hour',
  86400: '1 day',
};

/// The longest a message with a timer stays on the server whether or not it is
/// read (must match the server's MaxDisappearingLifetime).
const maxDisappearingDays = 30;

Future<int?> pickBurnSeconds(BuildContext context) => showModalBottomSheet<int>(
  context: context, useRootNavigator: true,
  builder: (c) => ListView(
    shrinkWrap: true,
    children: [
      const ListTile(title: Text('Disappear after reading')),
      for (final e in burnOptions.entries)
        ListTile(title: Text(e.value), onTap: () => Navigator.pop(c, e.key)),
      Padding(
        key: const Key('burn_limit_note'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Text(
          'A message nobody has read is deleted $maxDisappearingDays days after it was sent, at the latest.',
          style: Theme.of(c).textTheme.bodySmall,
        ),
      ),
    ],
  ),
);

/// Report reasons; keys match the server's accepted values.
const reportReasons = {
  'harassment': 'Harassment',
  'spam': 'Spam',
  'scam': 'Scam',
  'fake_profile': 'Fake profile',
  'inappropriate_content': 'Inappropriate content',
  'underage': 'Appears under 18',
  'other': 'Other',
};

Future<String?> pickReportReason(BuildContext context) =>
    showModalBottomSheet<String>(
      context: context, useRootNavigator: true,
      builder: (c) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Report this person')),
          for (final e in reportReasons.entries)
            ListTile(
              title: Text(e.value),
              onTap: () => Navigator.pop(c, e.key),
            ),
        ],
      ),
    );
