import 'dart:async';

import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/router/app_shell.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/shared/widgets/pill_tabs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

/// The owner's phone: 1200 px wide at density 600 is 320 dp, with text at 1.15.
/// Anything that fits here fits on a normal phone.
const phone = Size(320, 704);
const phoneText = 1.15;

/// Where a widget really is on screen, after any scaling above it (getRect keeps the unscaled size).
Rect shown(WidgetTester t, Finder f) => Rect.fromPoints(t.getTopLeft(f), t.getBottomRight(f));

void main() {
  group('the bottom bar', () {
    const names = ['Discover', 'Hotel', 'Groups', 'Chats', 'Profile'];

    Future<void> pump(WidgetTester t, int selected, {double scale = phoneText, ThemeData? theme}) async {
      t.view.physicalSize = phone;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.dark(),
        builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
        home: Scaffold(
          body: const SizedBox(),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
              child: PillNav(index: selected, onSelect: (_) {}),
            ),
          ),
        ),
      ));
      await t.pump(const Duration(seconds: 1));
    }

    for (var i = 0; i < names.length; i++) {
      testWidgets('${names[i]} selected: the word sits inside its pill with room either side', (t) async {
        await pump(t, i);
        final item = t.getRect(find.byKey(Key('nav_item_$i')));
        final word = shown(t, find.descendant(of: find.byKey(Key('nav_item_$i')), matching: find.text(names[i])));
        expect(word.left, greaterThanOrEqualTo(item.left + 2), reason: 'left edge');
        expect(word.right, lessThanOrEqualTo(item.right - 2), reason: 'right edge');
      });
    }

    testWidgets('every tab is wide enough to press', (t) async {
      await pump(t, 0);
      for (var i = 0; i < names.length; i++) {
        final r = t.getRect(find.byKey(Key('nav_item_$i')));
        expect(r.width, greaterThanOrEqualTo(48), reason: names[i]);
        expect(r.height, greaterThanOrEqualTo(48), reason: names[i]);
      }
    });

    testWidgets('does not overflow at the largest text size, in either theme', (t) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await pump(t, 0, scale: 2.4, theme: theme);
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('the shell uses less margin on a small screen than on a big one', (t) async {
      late double small, big;
      await t.pumpWidget(MaterialApp(home: MediaQuery(data: const MediaQueryData(size: Size(320, 700)), child: Builder(builder: (c) {
        small = AppShell.side(c);
        return const SizedBox();
      }))));
      await t.pumpWidget(MaterialApp(home: MediaQuery(data: const MediaQueryData(size: Size(412, 800)), child: Builder(builder: (c) {
        big = AppShell.side(c);
        return const SizedBox();
      }))));
      expect(small, lessThan(big));
    });
  });

  group('the Discover header', () {
    Future<void> pump(WidgetTester t, {double scale = phoneText}) async {
      t.view.physicalSize = phone;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const DiscoverScreen())]);
      await t.pumpWidget(ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(fakeClient((o) async => Reply(404))),
          nearbyProvider.overrideWith((ref) => Completer<List<PublicProfile>>().future),
        ],
        child: MaterialApp.router(
          theme: AppTheme.dark(),
          builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
          routerConfig: router,
        ),
      ));
      await t.pump(const Duration(seconds: 1));
    }

    for (final scale in [1.0, phoneText, 1.5, 2.4]) {
      testWidgets('the whole title shows, left of the buttons, at text ${scale}x', (t) async {
        await pump(t, scale: scale);
        final title = t.getRect(find.byKey(const Key('discover_title')));
        final firstButton = t.getRect(find.byKey(const Key('open_explore')));
        expect(title.right, lessThanOrEqualTo(firstButton.left), reason: 'the title must not run under the buttons');
        expect(find.text('Discover'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      });
    }

    testWidgets('the three buttons are all still on screen', (t) async {
      await pump(t);
      for (final tip in ['Explore', 'Filters', 'Boost']) {
        final r = t.getRect(find.byTooltip(tip));
        expect(r.right, lessThanOrEqualTo(phone.width), reason: tip);
        expect(r.width, greaterThanOrEqualTo(44), reason: tip);
      }
      await t.pumpWidget(const SizedBox());
    });
  });

  group('the pill tab row', () {
    Future<void> pump(WidgetTester t, List<String> labels, {double scale = phoneText, bool scrollable = false}) async {
      t.view.physicalSize = phone;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
        home: DefaultTabController(
          length: labels.length,
          child: Scaffold(appBar: AppBar(bottom: PillTabBar(scrollable: scrollable, tabs: [for (final l in labels) Tab(text: l)]))),
        ),
      ));
      await t.pump(const Duration(seconds: 1));
    }

    for (final scale in [1.0, phoneText, 1.5]) {
      testWidgets('Groups: "My groups" fits inside its own tab at text ${scale}x', (t) async {
        await pump(t, ['My groups', 'Invites', 'Matches'], scale: scale);
        // A tab clips its label to its own box (which already leaves out the padding).
        final tab = t.getRect(find.byType(Tab).first);
        final word = shown(t, find.text('My groups'));
        expect(word.left, greaterThanOrEqualTo(tab.left - 0.5), reason: 'left edge (it used to be cut off)');
        expect(word.right, lessThanOrEqualTo(tab.right + 0.5), reason: 'right edge (it used to be cut off)');
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('in an equal-width row each label shrinks to its tab instead of being cut off', (t) async {
      await pump(t, ['Swipe', 'Likes']);
      final box = t.widget<FittedBox>(find.descendant(of: find.byType(Tab).first, matching: find.byType(FittedBox)));
      expect(box.fit, BoxFit.scaleDown, reason: 'scaleDown only ever makes a label smaller, and only when it must');
      expect(t.getSize(find.text('Swipe')).width, greaterThan(20));
    });

    testWidgets('a scrolling row keeps its labels as they were', (t) async {
      await pump(t, ['Swipe', 'Top picks', 'Nearby', 'Likes you'], scrollable: true);
      expect(find.byType(FittedBox), findsNothing);
    });

    testWidgets('the tab text can still be found and tapped', (t) async {
      await pump(t, ['My groups', 'Invites', 'Matches']);
      await t.tap(find.text('Invites'));
      await t.pumpAndSettle();
      expect(DefaultTabController.of(t.element(find.byType(Scaffold))).index, 1);
    });
  });
}
