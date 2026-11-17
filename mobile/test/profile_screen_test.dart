import 'package:connectme/core/models.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/payments/payments_repository.dart';
import 'package:connectme/features/profile/profile_repository.dart';
import 'package:connectme/features/profile/screens/profile_screen.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

OwnProfile _me({String mode = 'open', String name = 'Maya', String mood = ''}) => OwnProfile(ref: 'r', mode: mode, displayName: name, age: 29, mood: mood);

Future<List<String>> _pump(
  WidgetTester t, {
  Future<OwnProfile> Function()? me,
  Account? account,
  ThemeData? theme,
  double textScale = 1,
  Size? size,
}) async {
  final went = <String>[];
  t.view.physicalSize = size ?? const Size(800, 2400);
  t.view.devicePixelRatio = size == null ? 2 : 1;
  addTearDown(t.view.reset);
  GoRoute stub(String path) => GoRoute(path: path, builder: (_, _) {
        went.add(path);
        return const Scaffold(body: Text('STUB'));
      });
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => const ProfileScreen()),
    stub('/profile/premium'),
    stub('/profile/coins'),
    stub('/profile/edit'),
    stub('/settings/activity'),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      meProvider.overrideWith((ref) => (me ?? () async => _me())()),
      accountProvider.overrideWith((ref) async => account ?? Account.fromJson({'coins': 120, 'tier': 'gold'})),
    ],
    child: MaterialApp.router(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      routerConfig: router,
    ),
  ));
  await t.pump();
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  return went;
}

void main() {
  group('the page', () {
    testWidgets('shows the person, the plan and the coins at a glance', (t) async {
      await _pump(t);
      expect(find.text('Maya'), findsOneWidget);
      expect(find.byKey(const Key('profile_header')), findsOneWidget);
      expect(find.byKey(const Key('mode_chip')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('quick_plan')), matching: find.text('Gold')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('quick_coins')), matching: find.text('120')), findsOneWidget);
    });

    testWidgets('a free account says Free', (t) async {
      await _pump(t, account: Account.fromJson({'coins': 0, 'tier': ''}));
      expect(find.descendant(of: find.byKey(const Key('quick_plan')), matching: find.text('Free')), findsOneWidget);
    });

    testWidgets('the plan and coins cards open their screens', (t) async {
      final went = await _pump(t);
      await t.tap(find.byKey(const Key('quick_plan')));
      await t.pumpAndSettle();
      expect(went, ['/profile/premium']);
    });

    testWidgets('the coins card opens coins', (t) async {
      final went = await _pump(t);
      await t.tap(find.byKey(const Key('quick_coins')));
      await t.pumpAndSettle();
      expect(went, ['/profile/coins']);
    });

    testWidgets('the edit button opens the editor', (t) async {
      final went = await _pump(t);
      await t.tap(find.byKey(const Key('edit_profile')));
      await t.pumpAndSettle();
      expect(went, ['/profile/edit']);
    });

    testWidgets('Sign-in activity is on the Privacy tab, one tap from there', (t) async {
      final went = await _pump(t);
      await t.tap(find.byKey(const Key('tab_privacy')));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const Key('activity')), 300, scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(find.byKey(const Key('activity')));
      await t.pump();
      await t.tap(find.byKey(const Key('activity')));
      await t.pumpAndSettle();
      expect(went, ['/settings/activity']);
    });

    testWidgets('the settings stay reachable', (t) async {
      await _pump(t);
      for (final k in ['about_you', 'your_prompts', 'verify_id', 'quiz', 'invisible']) {
        await t.scrollUntilVisible(find.byKey(Key(k)), 300, scrollable: find.byType(Scrollable).first);
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
    });
  });

  group('the status in the header', () {
    for (final status in ['Free this weekend', 'Up for a coffee', 'Just here to chat']) {
      testWidgets('"$status" is shown in full on your phone', (t) async {
        await _pump(t, me: () async => _me(mood: status), size: const Size(320, 704), textScale: 1.15);
        final text = find.descendant(of: find.byKey(const Key('status_pill')), matching: find.text(status));
        expect(text, findsOneWidget);
        expect(t.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse, reason: 'a status must not be cut to "Free this..."');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 2));
      });
    }

    testWidgets('it sits under the name and the chips, across the whole card', (t) async {
      await _pump(t, me: () async => _me(mood: 'Free this weekend'), size: const Size(320, 704));
      final header = t.getRect(find.byKey(const Key('profile_header')));
      final pill = t.getRect(find.byKey(const Key('status_pill')));
      final chip = t.getRect(find.byKey(const Key('mode_chip')));
      expect(pill.top, greaterThan(chip.bottom));
      expect(pill.left, lessThan(header.left + 30), reason: 'it starts at the card edge, not beside the avatar');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  });

  group('loading', () {
    testWidgets('keeps the shape of the page with a skeleton, not a spinner', (t) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          meProvider.overrideWith((ref) => Future<OwnProfile>.delayed(const Duration(hours: 1), _me)),
          accountProvider.overrideWith((ref) async => Account.fromJson({'coins': 1, 'tier': ''})),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const ProfileScreen()),
      ));
      await t.pump();
      expect(find.byKey(const Key('profile_skeleton')), findsOneWidget);
      expect(find.byType(SkeletonRow), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(hours: 2));
    });
  });

  group('each mode wears its own light', () {
    for (final mode in ['open', 'incognito', 'hotel']) {
      testWidgets(mode, (t) async {
        await _pump(t, me: () async => _me(mode: mode));
        expect(find.byKey(const Key('mode_chip')), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });

  group('in both themes at the largest text size', () {
    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      testWidgets(name, (t) async {
        await _pump(t, theme: theme, textScale: 2.4, me: () async => _me(name: 'Alexandria Montgomery-Fitzgerald'));
        expect(t.takeException(), isNull);
      });
    }
  });
}
