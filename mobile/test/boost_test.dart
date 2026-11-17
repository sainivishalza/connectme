import 'dart:async';

import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/payments/payments_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

Account _account({bool freeBoost = false}) => Account.fromJson({'coins': 120, 'tier': '', 'free_boost_available': freeBoost});

Future<FakeAdapter> _pump(WidgetTester t, {bool freeBoost = false, bool accountFails = false}) async {
  t.view.physicalSize = const Size(320, 704);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final client = fakeClient((o) async => o.path == '/matching/boost' ? Reply(204) : Reply(404));
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const DiscoverScreen())]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(client),
      nearbyProvider.overrideWith((ref) => Completer<List<PublicProfile>>().future),
      accountProvider.overrideWith((ref) async {
        if (accountFails) throw Exception('offline');
        return _account(freeBoost: freeBoost);
      }),
    ],
    child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  ));
  await t.pump(const Duration(seconds: 1));
  return client.dio.httpClientAdapter as FakeAdapter;
}

/// The Discover page never goes quiet (its background and skeletons animate), so wait a fixed time.
Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
  await t.pump(const Duration(milliseconds: 500));
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 6));
}

void main() {
  testWidgets('a boost asks first and says what it costs; "Not now" sends nothing', (t) async {
    final http = await _pump(t);
    await t.tap(find.byKey(const Key('boost')));
    await _settle(t);
    expect(find.byKey(const Key('boost_confirm')), findsOneWidget);
    expect(find.textContaining('costs $kBoostCoins coins'), findsOneWidget);
    expect(http.requests, isEmpty, reason: 'nothing is spent before they confirm');
    await t.tap(find.text('Not now'));
    await _settle(t);
    expect(http.requests, isEmpty);
    await _end(t);
  });

  testWidgets('confirming boosts exactly once', (t) async {
    final http = await _pump(t);
    await t.tap(find.byKey(const Key('boost')));
    await _settle(t);
    await t.tap(find.byKey(const Key('boost_go')));
    await _settle(t);
    expect(http.requests.where((r) => r.path == '/matching/boost').length, 1);
    await _end(t);
  });

  testWidgets('a free boost says it is free', (t) async {
    await _pump(t, freeBoost: true);
    await t.tap(find.byKey(const Key('boost')));
    await _settle(t);
    expect(find.textContaining('This one is free'), findsOneWidget);
    expect(find.textContaining('coins'), findsNothing);
    await _end(t);
  });

  testWidgets('if the balance cannot be read it still asks, and says it costs coins', (t) async {
    await _pump(t, accountFails: true);
    await t.tap(find.byKey(const Key('boost')));
    await _settle(t);
    expect(find.byKey(const Key('boost_confirm')), findsOneWidget);
    expect(find.textContaining('coins'), findsOneWidget);
    await _end(t);
  });

  testWidgets('the filter sheet has a title', (t) async {
    await _pump(t);
    await t.tap(find.byTooltip('Filters'));
    await _settle(t);
    expect(find.text('Filters'), findsWidgets);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.text('Filters')), findsOneWidget);
    await _end(t);
  });
}
