// The calm look of onboarding and Discover, kept on the other main screens:
// flat colour, no washes, glows or gradient buttons.
import 'dart:io';

import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/shared/widgets/avatar.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/discovery/widgets/profile_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';
import 'swipe_deck_test.dart' show people, person, png;

/// Sign-in, Chats, Hotel, Profile, the full profile view and what they share.
const _files = [
  'lib/features/auth/screens/login_screen.dart',
  'lib/features/auth/screens/register_screen.dart',
  'lib/features/chat/screens/chat_list_screen.dart',
  'lib/features/chat/widgets/message_bubble.dart',
  'lib/features/hotel_mode/screens/hotel_screen.dart',
  'lib/features/profile/screens/profile_screen.dart',
  'lib/features/profile/screens/edit_profile_screen.dart',
  'lib/features/profile/widgets/mode_switch.dart',
  'lib/features/profile/widgets/status.dart',
  'lib/features/discovery/widgets/profile_card.dart',
  'lib/features/picks/screens/daily_picks_screen.dart',
  'lib/shared/widgets/settings_kit.dart',
  'lib/shared/widgets/app_button.dart',
];

void main() {
  test('these screens draw no gradient, glow or colour wash', () {
    final found = <String>[];
    for (final path in _files) {
      final lines = File(path).readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.startsWith('//')) continue;
        if (RegExp(r'gradient|boxShadow|LightWash|\.wash\(').hasMatch(line)) found.add('$path:${i + 1} $line');
      }
    }
    expect(found, isEmpty, reason: found.join('; '));
  });

  testWidgets('the full profile view: two buttons of one size beside the bigger Like', (t) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [photoBytesProvider.overrideWith((ref, path) async => png)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: SingleChildScrollView(child: ProfileCard(profile: PublicProfile.fromJson(person('a', 'Ana')), onPass: () {}, onSuperLike: () {}, onLike: () {}))),
      ),
    ));
    await t.pump(const Duration(seconds: 1));
    double size(String k) => t.getSize(find.byKey(Key(k))).width;
    expect([size('pass'), size('superlike'), size('like')], [56, 56, 72]);
  });

  testWidgets('only the top card of the deck has the dark fade, so none peeks out below it', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const DiscoverScreen())]);
    await t.pumpWidget(ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(fakeClient(people([
          person('a', 'Ana', photos: ['p1']),
          person('b', 'Bea', photos: ['p2']),
          person('c', 'Cal', photos: ['p3']),
        ]))),
        photoBytesProvider.overrideWith((ref, path) async => png),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('deck_scrim')), findsOneWidget);

    // While the top card is being dragged away the next one is revealed, fade and all.
    final drag = await t.startGesture(t.getCenter(find.text('Ana, 30')));
    await drag.moveBy(const Offset(60, 0));
    await drag.moveBy(const Offset(60, 0));
    await t.pump();
    expect(find.byKey(const Key('deck_scrim')), findsNWidgets(2));
    await drag.up();
    await t.pumpAndSettle();
  });
}
