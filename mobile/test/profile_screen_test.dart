import 'package:connectme/core/models.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/payments/payments_repository.dart';
import 'package:connectme/features/profile/profile_repository.dart';
import 'package:connectme/features/profile/screens/profile_screen.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

OwnProfile _me({String mode = 'open', String name = 'Maya'}) => OwnProfile(ref: 'r', mode: mode, displayName: name, age: 29);

Future<List<String>> _pump(
  WidgetTester t, {
  Future<OwnProfile> Function()? me,
  Account? account,
  ThemeData? theme,
  double textScale = 1,
}) async {
  final went = <String>[];
  t.view.physicalSize = const Size(800, 2400);
  t.view.devicePixelRatio = 2;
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

    testWidgets('the settings stay reachable', (t) async {
      await _pump(t);
      for (final k in ['about_you', 'your_prompts', 'verify_id', 'quiz', 'invisible']) {
        await t.scrollUntilVisible(find.byKey(Key(k)), 300, scrollable: find.byType(Scrollable).first);
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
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
