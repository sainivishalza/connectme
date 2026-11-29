// Onboarding and Discover keep colour for information: a mode's light says which
// mode someone is in, and is not decoration (DESIGN.md).
import 'dart:async';
import 'dart:typed_data';

import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/router/app_shell.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/core/theme/tokens.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/discovery/widgets/deck_actions.dart';
import 'package:connectme/features/discovery/widgets/deck_card.dart';
import 'package:connectme/features/discovery/widgets/match_overlay.dart';
import 'package:connectme/features/onboarding/welcome_screen.dart';
import 'package:connectme/shared/widgets/app_button.dart';
import 'package:connectme/shared/widgets/avatar.dart';
import 'package:connectme/shared/widgets/brand_hero.dart';
import 'package:connectme/shared/widgets/glass.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:connectme/shared/widgets/states.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';
import 'swipe_deck_test.dart' show people, person, png;

final _scheme = AppTheme.light().colorScheme;

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> _card(WidgetTester t, Map<String, dynamic> json, {Future<Uint8List> Function()? photo}) async {
  _phone(t);
  await t.pumpWidget(ProviderScope(
    overrides: [photoBytesProvider.overrideWith((ref, path) => photo == null ? Future.value(png) : photo())],
    child: MaterialApp(theme: AppTheme.light(), home: Scaffold(body: SizedBox(width: 360, height: 560, child: DeckCard(profile: PublicProfile.fromJson(json))))),
  ));
  await t.pump();
}

Color? _nameColor(WidgetTester t) => t.widget<Text>(find.byKey(const Key('deck_name'))).style?.color;

Iterable<BoxDecoration> _decorations(WidgetTester t, Finder under) => [
      ...t.widgetList<DecoratedBox>(find.descendant(of: under, matching: find.byType(DecoratedBox))).map((d) => d.decoration),
      ...t.widgetList<Container>(find.descendant(of: under, matching: find.byType(Container))).map((c) => c.decoration),
    ].whereType<BoxDecoration>();

Future<void> _welcome(WidgetTester t, Map<String, dynamic> completeness) async {
  _phone(t);
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const WelcomeScreen())]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(fakeClient((o) async => o.path == '/users/me'
          ? Reply(200, {'ref': 'r', 'mode': 'open', 'display_name': 'Sam', 'onboarded': false, 'completeness': completeness})
          : Reply(404))),
    ],
    child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  ));
  await t.pumpAndSettle();
}

void main() {
  group('a card without a photo', () {
    testWidgets('is a quiet veil with dark text, not a gradient with a fade over it', (t) async {
      await _card(t, person('a', 'Maya'));
      final veil = t.widget<DecoratedBox>(find.byKey(const Key('photo_veil'))).decoration as BoxDecoration;
      expect(veil.gradient, isNull);
      expect(veil.color, _scheme.surfaceContainerHighest);
      expect(find.byKey(const Key('deck_scrim')), findsNothing);
      expect(_nameColor(t), _scheme.onSurface);
      expect(find.byType(Avatar), findsOneWidget, reason: 'the mode light stays on the avatar');
    });

    testWidgets('a photo keeps its dark fade and white text', (t) async {
      await _card(t, person('a', 'Maya', photos: ['p1']));
      expect(find.byKey(const Key('deck_scrim')), findsOneWidget);
      expect(find.byKey(const Key('photo_veil')), findsNothing);
      expect(_nameColor(t), Colors.white);
    });

    testWidgets('a photo on its way shows a skeleton, not a spinner', (t) async {
      await _card(t, person('a', 'Maya', photos: ['p1']), photo: () => Completer<Uint8List>().future);
      expect(find.descendant(of: find.byType(DeckCard), matching: find.byType(Skeleton)), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('someone with no name who is not anonymous is not called "Anonymous"', (t) async {
      await _card(t, person('a', ''));
      expect(find.textContaining('Anonymous'), findsNothing);
      expect(find.textContaining('Someone'), findsOneWidget);
    });
  });

  testWidgets('the drag stamps are sentence case, not heavy capitals', (t) async {
    await _card(t, person('a', 'Maya'));
    for (final (key, word) in [('stamp_like', 'Like'), ('stamp_nope', 'Pass'), ('stamp_super', 'Super like')]) {
      final text = t.widget<Text>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)));
      expect(text.data, word);
      expect(text.style!.fontWeight, FontWeight.w600);
    }
    expect(find.text('Tap for more'), findsNothing);
  });

  testWidgets('the deck buttons: one size beside the bigger like, no glow, no gradient, pass is not an error', (t) async {
    await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: DeckActions(onRewind: () {}, onPass: () {}, onSuperLike: () {}, onLike: () {}))));
    final sizes = {for (final k in ['rewind', 'pass', 'superlike']) t.getSize(find.byKey(Key(k))).width};
    expect(sizes, {56.0});
    expect(t.getSize(find.byKey(const Key('like'))).width, 72);
    for (final d in _decorations(t, find.byType(DeckActions))) {
      expect(d.boxShadow ?? const [], isEmpty);
      expect(d.gradient, isNull);
    }
    final pass = t.widget<IconButton>(find.descendant(of: find.byKey(const Key('pass')), matching: find.byType(IconButton)));
    expect(pass.color, isNot(_scheme.error));
  });

  testWidgets('Discover has no colour wash, and its tabs, card and title share a left edge', (t) async {
    _phone(t);
    final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const DiscoverScreen())]);
    await t.pumpWidget(ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(fakeClient(people([person('a', 'Ana')]))),
        photoBytesProvider.overrideWith((ref, path) async => png),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ));
    await t.pumpAndSettle();
    expect(find.byType(PageSurface), findsNothing);
    expect(t.getRect(find.byType(DeckCard)).left, 20);
    expect(t.getRect(find.byKey(const Key('discover_title'))).left, 20);
    expect(t.widget<TabBar>(find.byType(TabBar)).padding, const EdgeInsets.symmetric(horizontal: 20));
  });

  testWidgets('the bottom bar marks the open tab with one flat colour and casts no shadow', (t) async {
    await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(bottomNavigationBar: PillNav(index: 0, onSelect: (_) {}))));
    final selected = t.widget<AnimatedContainer>(find.descendant(of: find.byKey(const Key('nav_item_0')), matching: find.byType(AnimatedContainer))).decoration! as BoxDecoration;
    expect(selected.gradient, isNull);
    expect(selected.color, isNotNull);
    expect(t.widget<GlassPanel>(find.byType(GlassPanel)).shadow, isFalse);
  });

  testWidgets('the empty-state emblem is one quiet mark: no gradient, glow or bounce', (t) async {
    await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: const Scaffold(body: EmptyEmblem(icon: Icons.favorite_border))));
    for (final d in _decorations(t, find.byType(EmptyEmblem))) {
      expect(d.gradient, isNull);
      expect(d.boxShadow ?? const [], isEmpty);
    }
    expect(find.descendant(of: find.byType(EmptyEmblem), matching: find.byType(TweenAnimationBuilder<double>)), findsNothing);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
  });

  testWidgets('a match is announced calmly', (t) async {
    late BuildContext context;
    await t.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.light(), home: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }))));
    showMatchOverlay(context, profile: PublicProfile.fromJson(person('a', 'Ana')), onSayHi: () {});
    await t.pumpAndSettle();
    final title = t.widget<Text>(find.byKey(const Key('match_title')));
    expect(title.data, "It's a match");
    expect(title.style!.fontWeight, FontWeight.w400);
  });

  group('one accent, no gradients', () {
    testWidgets('Like wears the accent', (t) async {
      await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: DeckActions(onRewind: () {}, onPass: () {}, onSuperLike: () {}, onLike: () {}))));
      final fills = _decorations(t, find.byKey(const Key('like'))).map((d) => d.color).toList();
      expect(fills, contains(_scheme.secondary));
    });

    testWidgets('the open tab wears a soft tint of the same accent', (t) async {
      await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(bottomNavigationBar: PillNav(index: 0, onSelect: (_) {}))));
      final selected = t.widget<AnimatedContainer>(find.descendant(of: find.byKey(const Key('nav_item_0')), matching: find.byType(AnimatedContainer))).decoration! as BoxDecoration;
      expect(selected.color, _scheme.secondaryContainer);
    });

    testWidgets("an avatar's ring and veil are flat colours", (t) async {
      await t.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.light(), home: const Scaffold(body: Avatar(name: '', anonymous: true, mode: 'incognito')))));
      final all = _decorations(t, find.byType(Avatar)).toList();
      expect(all, isNotEmpty);
      for (final d in all) {
        expect(d.gradient, isNull);
      }
      expect(all.map((d) => d.color), containsAll([ModeLight.dusk.solid, ModeLight.dusk.start]));
    });

    testWidgets("a card's edge is the same colour as its mode's ring", (t) async {
      await _card(t, person('a', 'Maya'));
      final edge = t.widget<DecoratedBox>(find.byKey(const Key('deck_edge'))).decoration as BoxDecoration;
      expect((edge.border! as Border).top.color, ModeLight.daylight.solid);
    });

    testWidgets('a hidden person is explained once on their card', (t) async {
      await _card(t, person('a', '')..['anonymous'] = true);
      expect(find.textContaining('until you both reveal'), findsOneWidget);
    });
  });

  group('the welcome', () {
    testWidgets('looks the same on every step, in the plain primary style', (t) async {
      await _welcome(t, {'percent': 40, 'next_steps': ['add_photo']});
      BoxDecoration bar(int k) => t.widget<AnimatedContainer>(find.byKey(Key('dot_$k'))).decoration! as BoxDecoration;
      expect(find.byType(PageSurface), findsNothing);
      for (var step = 0; step < 3; step++) {
        expect(t.widget<AppButton>(find.byKey(const Key('welcome_do'))).light, isNull, reason: 'step $step');
        expect(bar(step).color, _scheme.secondary);
        expect(bar(step).gradient, isNull);
        expect(bar(step + 1).color, _scheme.surfaceContainerHighest);
        expect(_decorations(t, find.byKey(const Key('welcome_emblem'))), isEmpty, reason: 'a plain icon');
        await t.tap(find.byKey(const Key('welcome_next')));
        await t.pumpAndSettle();
      }
    });

    testWidgets('lines up, and starts near the top', (t) async {
      await _welcome(t, {'percent': 40, 'next_steps': ['add_photo']});
      final button = t.getRect(find.byKey(const Key('welcome_do')));
      expect(t.getRect(find.byKey(const Key('dot_4'))).right, button.right);
      expect(t.getRect(find.text('Skip for now')).right, lessThanOrEqualTo(button.right));
      expect(t.getRect(find.byKey(const Key('welcome_title'))).top, lessThan(844 / 3));
      expect(find.text('Welcome'), findsNothing, reason: 'one headline per screen');
    });

    testWidgets('says when a step is already done', (t) async {
      await _welcome(t, {
        'percent': 95,
        'next_steps': ['verify_id'],
        'steps': [
          {'key': 'add_photo', 'points': 20, 'done': true},
          {'key': 'set_goal', 'points': 10, 'done': false},
        ],
      });
      expect(find.byKey(const Key('welcome_done')), findsOneWidget);
      await t.tap(find.byKey(const Key('welcome_next')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('welcome_done')), findsNothing, reason: 'the goal is not set yet');
    });
  });
}
