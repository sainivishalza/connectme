import 'package:connectme/core/models.dart';
import 'package:connectme/core/network/api_client.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/payments/payments_repository.dart';
import 'package:connectme/features/payments/screens/payments_screens.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

class _Opener implements UrlOpener {
  final opened = <String>[];
  @override
  Future<bool> open(String url) async {
    opened.add(url);
    return true;
  }
}

Account _account({String tier = '', DateTime? endsAt, bool cancelsAtEnd = false, DateTime? paymentIssueUntil, int trialDays = 0}) => Account.fromJson({
      'coins': 120,
      'tier': tier,
      'coin_packs': [
        {'id': 'small', 'coins': 100, 'price_cents': 499},
        {'id': 'big', 'coins': 500, 'price_cents': 1999},
      ],
      'subscription_ends_at': endsAt?.toIso8601String(),
      'cancels_at_period_end': cancelsAtEnd,
      'payment_issue_until': paymentIssueUntil?.toIso8601String(),
      'trial_days_offered': trialDays,
    });

class _Rig {
  _Rig({this.delay = Duration.zero}) {
    client = fakeClient((o) async {
      await Future<void>.delayed(delay);
      if (o.path == '/payments/coins') return Reply(200, {'checkout_url': 'https://pay.test/checkout'});
      return Reply(204);
    });
  }
  final Duration delay;
  late final ApiClient client;
  final opener = _Opener();
  FakeAdapter get http => client.dio.httpClientAdapter as FakeAdapter;
}

Future<void> _pump(
  WidgetTester t,
  Widget home,
  _Rig rig, {
  Account? account,
  List<Gift> gifts = const [],
  List<ReceivedGift> received = const [],
  bool loading = false,
  ThemeData? theme,
  double textScale = 1.15,
}) async {
  t.view.physicalSize = const Size(320, 704);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(rig.client),
      urlOpenerProvider.overrideWithValue(rig.opener),
      accountProvider.overrideWith((ref) => loading ? Future<Account>.delayed(const Duration(hours: 1), _account) : Future.value(account ?? _account())),
      giftCatalogProvider.overrideWith((ref) async => gifts),
      receivedGiftsProvider.overrideWith((ref) async => received),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      home: home,
    ),
  ));
  await t.pump();
  await t.pump();
  await t.pump(const Duration(seconds: 1));
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(hours: 2));
}

class _OpenShop extends ConsumerWidget {
  const _OpenShop();
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Scaffold(body: Center(child: TextButton(onPressed: () => showGiftShop(context, ref, toRef: 'ref1'), child: const Text('open'))));
}

void main() {
  final rose = Gift(id: 'rose', name: 'Rose', coins: 10);
  final wine = Gift(id: 'wine', name: 'Champagne', coins: 50);

  group('subscription', () {
    testWidgets('shows the renewal day as a date, not a raw timestamp', (t) async {
      await _pump(t, const SubscriptionScreen(), _Rig(), account: _account(tier: 'gold', endsAt: DateTime(2026, 12, 5, 14, 30)));
      expect(find.byKey(const Key('plan_date')), findsOneWidget);
      final text = t.widget<Text>(find.byKey(const Key('plan_date'))).data!;
      expect(text, startsWith('Renews on '));
      expect(text, contains('2026'));
      expect(text, isNot(contains('-12-')), reason: 'not 2026-12-05');
      await _end(t);
    });

    testWidgets('the Gold card (name, Most popular badge and price) fits on your phone', (t) async {
      await _pump(t, const SubscriptionScreen(), _Rig(), account: _account());
      expect(find.text('Most popular'), findsOneWidget);
      expect(t.takeException(), isNull, reason: 'the title row used to overflow by 52 px at the text size on your phone');
      await _end(t);
    });

    testWidgets('a failed renewal says so, with the date the plan lasts to and what to do', (t) async {
      await _pump(t, const SubscriptionScreen(), _Rig(),
          account: _account(tier: 'gold', endsAt: DateTime(2026, 12, 5), paymentIssueUntil: DateTime(2026, 12, 8)));
      expect(find.byKey(const Key('payment_notice')), findsOneWidget);
      final text = t.widget<Text>(find.descendant(of: find.byKey(const Key('payment_notice')), matching: find.byType(Text))).data!;
      expect(text, contains('2026'));
      expect(text, contains('keep your plan until'));
      expect(text, contains('update your card'));
      await _end(t);
    });

    testWidgets('a free trial on offer says how long and when the card is charged', (t) async {
      await _pump(t, const SubscriptionScreen(), _Rig(), account: _account(trialDays: 7));
      final text = t.widget<Text>(find.byKey(const Key('trial_note'))).data!;
      expect(text, contains('free for 7 days'));
      expect(text, contains('card is charged when the trial ends'));
      await _end(t);
    });

    testWidgets('no trial note without a trial, or for someone who already has a plan', (t) async {
      await _pump(t, const SubscriptionScreen(), _Rig(), account: _account());
      expect(find.byKey(const Key('trial_note')), findsNothing);
      await _end(t);
      await _pump(t, const SubscriptionScreen(), _Rig(), account: _account(tier: 'gold', endsAt: DateTime(2026, 12, 5), trialDays: 7));
      expect(find.byKey(const Key('trial_note')), findsNothing);
      await _end(t);
    });

    testWidgets('a healthy plan shows no payment notice', (t) async {
      await _pump(t, const SubscriptionScreen(), _Rig(), account: _account(tier: 'gold', endsAt: DateTime(2026, 12, 5)));
      expect(find.byKey(const Key('payment_notice')), findsNothing);
      await _end(t);
    });

    testWidgets('keeps the shape of the page while loading', (t) async {
      await _pump(t, const SubscriptionScreen(), _Rig(), loading: true);
      expect(find.byType(SkeletonRow), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await _end(t);
    });
  });

  group('coins', () {
    testWidgets('keeps the shape of the page while loading', (t) async {
      await _pump(t, const CoinShopScreen(), _Rig(), loading: true);
      expect(find.byType(SkeletonRow), findsWidgets);
      await _end(t);
    });

    testWidgets('a second tap while a checkout is opening does not open another', (t) async {
      final rig = _Rig(delay: const Duration(seconds: 1));
      await _pump(t, const CoinShopScreen(), rig);
      await t.tap(find.byKey(const Key('buy_small')));
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.byKey(const Key('buy_big')), warnIfMissed: false);
      await t.tap(find.byKey(const Key('buy_small')), warnIfMissed: false);
      await t.pump(const Duration(seconds: 2));
      expect(rig.http.requests.where((r) => r.path == '/payments/coins').length, 1);
      expect(rig.opener.opened, ['https://pay.test/checkout']);
      await _end(t);
    });

    testWidgets('after the checkout opens, the buttons work again', (t) async {
      final rig = _Rig();
      await _pump(t, const CoinShopScreen(), rig);
      await t.tap(find.byKey(const Key('buy_small')));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.byKey(const Key('buy_big')));
      await t.pump(const Duration(milliseconds: 200));
      expect(rig.opener.opened.length, 2);
      await _end(t);
    });
  });

  group('gifts received', () {
    testWidgets('says when it arrived as a date, not a raw timestamp', (t) async {
      final g = ReceivedGift(giftId: 'rose', name: 'Rose', fromRef: 'x', createdAt: DateTime(2026, 11, 5, 14, 23, 11));
      await _pump(t, const GiftsScreen(), _Rig(), received: [g]);
      final sub = find.textContaining('From someone special on');
      expect(sub, findsOneWidget);
      final text = t.widget<Text>(sub).data!;
      expect(text, contains('2026'));
      expect(text, isNot(contains('14:23:11')), reason: 'no seconds');
      await _end(t);
    });
  });

  group('the gift shop', () {
    Future<_Rig> open(WidgetTester t) async {
      final rig = _Rig();
      await _pump(t, const _OpenShop(), rig, gifts: [rose, wine]);
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return rig;
    }

    testWidgets('asks before spending coins, and "Not now" sends nothing', (t) async {
      final rig = await open(t);
      expect(find.text('Send a gift'), findsOneWidget);
      await t.tap(find.byKey(const Key('gift_wine')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('gift_confirm')), findsOneWidget);
      expect(find.text('It costs 50 coins.'), findsOneWidget);
      expect(rig.http.requests, isEmpty);
      await t.tap(find.text('Not now'));
      await t.pumpAndSettle();
      expect(rig.http.requests, isEmpty);
      await _end(t);
    });

    testWidgets('confirming sends exactly one gift', (t) async {
      final rig = await open(t);
      await t.tap(find.byKey(const Key('gift_rose')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('gift_send')));
      await t.pumpAndSettle();
      expect(rig.http.requests.where((r) => r.path == '/payments/gift').length, 1);
      await _end(t);
    });

    testWidgets('a second tap while the gift is on its way sends nothing more', (t) async {
      final rig = _Rig(delay: const Duration(seconds: 3));
      await _pump(t, const _OpenShop(), rig, gifts: [rose, wine]);
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('gift_rose')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('gift_send')));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1)); // the dialog has closed; the gift is still on its way
      await t.tap(find.byKey(const Key('gift_wine')), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('gift_confirm')), findsNothing, reason: 'no second confirmation while one is sending');
      await t.pump(const Duration(seconds: 4));
      expect(rig.http.requests.where((r) => r.path == '/payments/gift').length, 1);
      await _end(t);
    });
  });

  for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
    testWidgets('the three screens do not overflow at the largest text size on your phone ($name)', (t) async {
      for (final screen in [const SubscriptionScreen(), const CoinShopScreen(), const GiftsScreen()]) {
        await _pump(t, screen, _Rig(), theme: theme, textScale: 2.4, account: _account(tier: 'gold', endsAt: DateTime(2026, 12, 5)));
        expect(t.takeException(), isNull, reason: '${screen.runtimeType}');
        await _end(t);
      }
    });
  }
}
