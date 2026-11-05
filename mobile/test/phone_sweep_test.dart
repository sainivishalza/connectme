
import 'package:connectme/core/models.dart';
import 'package:connectme/core/network/token_store.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/auth/screens/verify_screen.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/group_dates/screens/browse_groups_screen.dart';
import 'package:connectme/features/group_dates/screens/create_group_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

/// Screens that no other test opens: each must fit your phone (320 wide) at the
/// text size you use and at the largest size, in both themes.
Future<void> _pump(WidgetTester t, Widget screen, {required ThemeData theme, required double scale, bool nearbyEmpty = false}) async {
  t.view.physicalSize = const Size(320, 704);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final tokens = MemoryTokenStore();
  final client = fakeClient((o) async => Reply(404), tokens: tokens);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => screen),
    GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('LOGIN'))),
  ]);
  await t.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: [
      apiClientProvider.overrideWithValue(client),
      tokenStoreProvider.overrideWithValue(tokens),
      nearbyProvider.overrideWith((ref) async => nearbyEmpty ? <PublicProfile>[] : [PublicProfile.fromJson({'ref': 'a', 'mode': 'open', 'anonymous': false, 'display_name': 'Alexandria Montgomery-Fitzgerald', 'age': 29, 'intro': 'Museums on weekdays, markets on Sundays.', 'distance': 'within 1 km', 'hotel_name': 'The Pearl River Hotel and Residences', 'tags': ['coffee', 'long walks', 'jazz', 'climbing', 'cooking']})]),
    ],
    child: MaterialApp.router(
      theme: theme,
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
      routerConfig: router,
    ),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
  await t.pump(const Duration(seconds: 1));
}

void main() {
  final screens = <String, Widget>{
    'Forgot password': const ForgotScreen(),
    'Verify your email': const VerifyScreen(),
    'Reset your password': const VerifyScreen(mode: VerifyMode.resetPassword),
    'New group': const CreateGroupScreen(),
    'Find groups nearby': const BrowseGroupsScreen(groupId: 'g1'),
    'Nearby list': const Scaffold(body: NearbyList()),
  };
  for (final e in screens.entries) {
    for (final (mode, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      for (final scale in [1.15, 2.4]) {
        testWidgets('${e.key} fits your phone at text ${scale}x ($mode)', (t) async {
          await _pump(t, e.value, theme: theme, scale: scale);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(hours: 1));
        });
      }
    }
  }

  testWidgets('Nearby with nobody around says so', (t) async {
    await _pump(t, const Scaffold(body: NearbyList()), theme: AppTheme.light(), scale: 1.15, nearbyEmpty: true);
    expect(find.text('No one nearby'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(hours: 1));
  });
}
