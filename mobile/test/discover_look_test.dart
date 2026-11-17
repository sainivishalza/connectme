import 'dart:async';

import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/discovery/widgets/deck_actions.dart';
import 'package:connectme/features/discovery/widgets/deck_card.dart';
import 'package:connectme/shared/widgets/avatar.dart';
import 'package:connectme/shared/widgets/brand_hero.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';
import 'swipe_deck_test.dart' show people, person, png;

Future<void> _pumpDiscover(WidgetTester t, Handler h) async {
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const DiscoverScreen())]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(fakeClient(h)),
      photoBytesProvider.overrideWith((ref, path) async => png),
    ],
    child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  ));
}

void main() {
  group('the card', () => testCard());
  group('the page', () => testPage());
}

void testCard() {
  Future<void> pumpCard(WidgetTester t, PublicProfile p) => t.pumpWidget(ProviderScope(
        overrides: [photoBytesProvider.overrideWith((ref, path) async => png)],
        child: MaterialApp(theme: AppTheme.light(), home: Scaffold(body: SizedBox(width: 360, height: 560, child: DeckCard(profile: p)))),
      ));

  testWidgets('without a photo, the placeholder sits in the upper part of the card, clear of the name and the pills', (t) async {
    final p = PublicProfile.fromJson({
      ...person('a', 'Maya', details: {'goal': 'short_term', 'height_cm': 181}),
      'mood': 'curious',
      'intro': 'Climbing, slow mornings and bad puns.',
    });
    // The card as it is on a 320 dp phone: narrow, and not much taller than wide.
    await t.pumpWidget(ProviderScope(
      overrides: [photoBytesProvider.overrideWith((ref, path) async => png)],
      child: MaterialApp(theme: AppTheme.light(), home: Scaffold(body: Center(child: SizedBox(width: 280, height: 340, child: DeckCard(profile: p))))),
    ));
    await t.pump();
    final avatar = t.getRect(find.byType(Avatar));
    final card = t.getRect(find.byType(DeckCard));
    expect(avatar.center.dy, lessThan(card.center.dy - 20), reason: 'the placeholder is held in the upper part, where the name and pills are not');
  });

  testWidgets('shows the name and age as one line, the facts as chips, and an edge in their light', (t) async {
    await pumpCard(t, PublicProfile.fromJson(person('a', 'Isabelle', photos: ['p1'])));
    await t.pump();
    expect(find.text('Isabelle, 30'), findsOneWidget);
    expect(find.text('within 2 km'), findsOneWidget);
    expect(find.byKey(const Key('deck_edge')), findsOneWidget);
  });

  testWidgets('a long name stays on one line instead of pushing the card around', (t) async {
    await pumpCard(t, PublicProfile.fromJson(person('a', 'Alexandria Montgomery-Fitzgerald the Third')));
    await t.pump();
    final name = t.widget<Text>(find.byKey(const Key('deck_name')));
    expect(name.maxLines, 1);
    expect(name.overflow, TextOverflow.ellipsis);
    expect(t.takeException(), isNull);
  });

  testWidgets('the like button is the biggest and buzzes harder than the others', (t) async {
    final buzzes = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') buzzes.add(call.arguments as String);
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: DeckActions(onRewind: () {}, onPass: () {}, onSuperLike: () {}, onLike: () {})),
    ));
    final like = t.getSize(find.byKey(const Key('like'))).width;
    for (final k in ['rewind', 'pass', 'superlike']) {
      expect(like, greaterThan(t.getSize(find.byKey(Key(k))).width), reason: k);
    }
    await t.tap(find.byKey(const Key('pass')));
    await t.tap(find.byKey(const Key('like')));
    expect(buzzes, ['HapticFeedbackType.selectionClick', 'HapticFeedbackType.mediumImpact']);
  });

  testWidgets('a disabled button does nothing and does not buzz', (t) async {
    final buzzes = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') buzzes.add(call.arguments as String);
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: DeckActions(onRewind: null, onPass: null, onSuperLike: null, onLike: null)),
    ));
    await t.tap(find.byKey(const Key('like')), warnIfMissed: false);
    expect(buzzes, isEmpty);
  });
}

void testPage() {
  testWidgets('while the deck loads it keeps its shape with a skeleton, not a spinner', (t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const DiscoverScreen())]);
    await t.pumpWidget(ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(fakeClient((o) async => Reply(404))),
        nearbyProvider.overrideWith((ref) => Completer<List<PublicProfile>>().future),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ));
    await t.pump();
    expect(find.byType(SkeletonCard), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await t.pumpWidget(const SizedBox()); // stop the shimmer before the test ends
  });

  testWidgets('the header is a title, three round buttons, and pill tabs', (t) async {
    await _pumpDiscover(t, people([person('a', 'Ana')]));
    await t.pumpAndSettle();
    expect(find.text('Discover'), findsOneWidget);
    for (final tip in ['Explore', 'Filters', 'Boost']) {
      expect(find.byTooltip(tip), findsOneWidget, reason: tip);
    }
    final bar = t.widget<TabBar>(find.byType(TabBar));
    final deco = bar.indicator as BoxDecoration;
    expect(deco.borderRadius, BorderRadius.circular(999), reason: 'a filled pill, not an underline');
    for (final label in ['Swipe', 'Top picks', 'Nearby', 'Likes you']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('a quiet wash sits behind the page, and the page still works on top of it', (t) async {
    await _pumpDiscover(t, people([person('a', 'Ana')]));
    await t.pumpAndSettle();
    expect(find.byType(LightWash), findsOneWidget);
    expect(find.text('Ana, 30'), findsOneWidget);
  });

  testWidgets('the wash can be turned down', (t) async {
    double alpha(double strength) {
      final w = LightWash(strength: strength, child: const SizedBox());
      return w.strength;
    }

    expect(alpha(0.4), lessThan(alpha(1)));
    await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: const LightWash(strength: 0.4, child: SizedBox())));
    final gradients = t.widgetList<DecoratedBox>(find.byType(DecoratedBox)).map((d) => (d.decoration as BoxDecoration).gradient).whereType<RadialGradient>().toList();
    await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: const LightWash(child: SizedBox())));
    final full = t.widgetList<DecoratedBox>(find.byType(DecoratedBox)).map((d) => (d.decoration as BoxDecoration).gradient).whereType<RadialGradient>().toList();
    expect(gradients.first.colors.first.a, lessThan(full.first.colors.first.a));
  });

  testWidgets('an anonymous person still gets a card with their light, not a blank', (t) async {
    await _pumpDiscover(t, people([person('a', 'Ana')..['anonymous'] = true..['photos'] = <String>[]]));
    await t.pumpAndSettle();
    expect(find.byType(Avatar), findsWidgets);
    expect(find.byKey(const Key('deck_edge')), findsOneWidget);
  });
}
