// Naming someone you never want to meet, by email or phone, and taking it back.
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/safety/blocked_contacts_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  final entries = <Map<String, dynamic>>[];
  final sent = <String>[];

  Future<void> open(WidgetTester t, {bool refuse = false}) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    entries.clear();
    sent.clear();
    final api = fakeClient((o) async {
      if (o.method == 'POST') {
        if (refuse) return Reply(422, {'error': 'enter an email address or a phone number with its country code'});
        sent.add((o.data as Map)['contact'] as String);
        entries.add({'id': 'c1', 'hint': 'a***@example.com', 'created_at': '2026-12-01T00:00:00Z'});
        return Reply(204);
      }
      if (o.method == 'DELETE') {
        sent.add('delete ${o.path}');
        entries.clear();
        return Reply(204);
      }
      return Reply(200, {'contacts': entries});
    });
    await t.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: MaterialApp(theme: AppTheme.light(), home: const BlockedContactsScreen()),
    ));
    await t.pumpAndSettle();
  }

  Future<void> add(WidgetTester t, String text) async {
    await t.enterText(find.byKey(const Key('contact_input')), text);
    await t.tap(find.byKey(const Key('contact_add')));
    await t.pumpAndSettle();
  }

  testWidgets('add an entry, see only the masked hint, remove it', (t) async {
    await open(t);
    expect(find.textContaining('never see each other'), findsOneWidget);
    await add(t, '  ana@example.com ');
    expect(sent, ['ana@example.com']);
    expect(find.text('a***@example.com'), findsOneWidget);
    expect(find.text('ana@example.com'), findsNothing, reason: 'the box is cleared');
    await t.tap(find.byKey(const Key('contact_remove_c1')));
    await t.pumpAndSettle();
    expect(sent.last, contains('/moderation/blocked-contacts/c1'));
    expect(find.text('a***@example.com'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a refused entry stays in the box with the reason shown', (t) async {
    await open(t, refuse: true);
    await add(t, 'nonsense');
    expect(find.textContaining('country code'), findsWidgets);
    expect(find.text('nonsense'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
