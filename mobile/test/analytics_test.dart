import 'dart:convert';

import 'package:connectme/core/analytics.dart';
import 'package:connectme/core/features.dart';
import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/payments/payments_repository.dart';
import 'package:connectme/features/payments/screens/payments_screens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Account _account() => Account.fromJson({
      'coins': 10,
      'tier': '',
      'coin_packs': [
        {'id': 'small', 'coins': 100, 'price_cents': 499},
      ],
      'plans': [
        {'tier': 'silver', 'price_cents': 999, 'currency': 'usd', 'interval': 'month'},
        {'tier': 'gold', 'price_cents': 1999, 'currency': 'usd', 'interval': 'month'},
        {'tier': 'platinum', 'price_cents': 3999, 'currency': 'usd', 'interval': 'month'},
      ],
    });

class _Rig {
  _Rig({this.analyticsOn = true, this.failing = false}) {
    client = fakeClient((o) async {
      if (o.path == '/analytics/events') return failing ? Reply(500, {'error': 'boom'}) : Reply(204);
      if (o.path == '/payments/subscribe' || o.path == '/payments/coins') return Reply(200, {'checkout_url': 'https://pay.test/x'});
      return Reply(404);
    });
  }
  final bool analyticsOn;
  final bool failing;
  late final dynamic client;
  FakeAdapter get http => client.dio.httpClientAdapter as FakeAdapter;

  /// The events that reached the server, as {name, source, item}.
  List<Map<String, dynamic>> get sent => [
        for (final r in http.requests.where((r) => r.path == '/analytics/events')) Map<String, dynamic>.from(r.data is String ? jsonDecode(r.data as String) as Map : r.data as Map),
      ];

  List<Override> get overrides => [
        apiClientProvider.overrideWithValue(client),
        featuresProvider.overrideWith((ref) async => Features({'analytics': analyticsOn})),
        accountProvider.overrideWith((ref) async => _account()),
      ];
}

Future<void> _pump(WidgetTester t, Widget home, _Rig rig, {List<Override> extra = const []}) async {
  t.view.physicalSize = const Size(320, 704);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [...rig.overrides, ...extra],
    child: MaterialApp(theme: AppTheme.light(), home: home),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(seconds: 1));
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(hours: 2));
}

void main() {
  group('the tracker', () {
    test('sends nothing while analytics is switched off', () async {
      final rig = _Rig(analyticsOn: false);
      final c = ProviderContainer(overrides: rig.overrides);
      addTearDown(c.dispose);
      c.read(analyticsProvider).track('paywall_viewed', source: 'plan_screen');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(rig.sent, isEmpty);
    });

    test('sends exactly the name, screen and item when it is on', () async {
      final rig = _Rig();
      final c = ProviderContainer(overrides: rig.overrides);
      addTearDown(c.dispose);
      c.read(analyticsProvider).track('plan_selected', source: 'plan_screen', item: 'gold');
      c.read(analyticsProvider).track('paywall_viewed');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(rig.sent, [
        {'name': 'plan_selected', 'source': 'plan_screen', 'item': 'gold'},
        {'name': 'paywall_viewed'},
      ]);
    });

    test('a failing server is dropped quietly and never reaches the member', () async {
      final rig = _Rig(failing: true);
      final c = ProviderContainer(overrides: rig.overrides);
      addTearDown(c.dispose);
      expect(() => c.read(analyticsProvider).track('paywall_viewed', source: 'coin_shop'), returnsNormally);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(rig.sent.length, 1, reason: 'it tried once and gave up');
    });
  });

  group('the paywall screens report what they show', () {
    testWidgets('the plan screen reports a view, then the plan that was picked', (t) async {
      final rig = _Rig();
      await _pump(t, const SubscriptionScreen(), rig);
      expect(rig.sent, [
        {'name': 'paywall_viewed', 'source': 'plan_screen'},
      ]);
      await t.scrollUntilVisible(find.byKey(const Key('tier_gold')), 300, scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(find.byKey(const Key('tier_gold')));
      await t.pump();
      await t.tap(find.byKey(const Key('tier_gold')));
      await t.pump(const Duration(milliseconds: 200));
      expect(rig.sent.last, {'name': 'plan_selected', 'source': 'plan_screen', 'item': 'gold'});
      expect(rig.http.requests.where((r) => r.path == '/payments/subscribe').length, 1);
      await _end(t);
    });

    testWidgets('the coin shop reports a view, then the pack that was picked', (t) async {
      final rig = _Rig();
      await _pump(t, const CoinShopScreen(), rig);
      expect(rig.sent, [
        {'name': 'paywall_viewed', 'source': 'coin_shop'},
      ]);
      await t.tap(find.byKey(const Key('buy_small')));
      await t.pump(const Duration(milliseconds: 200));
      expect(rig.sent.last, {'name': 'pack_selected', 'source': 'coin_shop', 'item': 'small'});
      await _end(t);
    });

    testWidgets('"Likes you" reports an offer only when there is someone to show', (t) async {
      final rig = _Rig();
      await _pump(t, const Scaffold(body: LikesYouList()), rig,
          extra: [likesYouProvider.overrideWith((ref) async => const LikesYou(count: 3, locked: true, profiles: []))]);
      expect(rig.sent, [
        {'name': 'paywall_viewed', 'source': 'likes_you'},
      ]);
      await _end(t);

      final none = _Rig();
      await _pump(t, const Scaffold(body: LikesYouList()), none,
          extra: [likesYouProvider.overrideWith((ref) async => const LikesYou(count: 0, locked: true, profiles: []))]);
      expect(none.sent, isEmpty, reason: '"No likes yet" is not an offer');
      await _end(t);
    });

    testWidgets('with analytics off, the screens send nothing at all', (t) async {
      final rig = _Rig(analyticsOn: false);
      await _pump(t, const SubscriptionScreen(), rig);
      await t.scrollUntilVisible(find.byKey(const Key('tier_gold')), 300, scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(find.byKey(const Key('tier_gold')));
      await t.pump();
      await t.tap(find.byKey(const Key('tier_gold')));
      await t.pump(const Duration(milliseconds: 200));
      expect(rig.http.requests.where((r) => r.path == '/payments/subscribe').length, 1, reason: 'the tap really started the purchase');
      expect(rig.sent, isEmpty);
      await _end(t);
    });
  });
}
