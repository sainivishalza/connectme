import 'package:connectme/core/models.dart';
import 'package:connectme/core/features.dart';
import 'package:connectme/core/network/api_client.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/router/app_router.dart';
import 'package:connectme/core/router/not_found_screen.dart';
import 'package:connectme/features/auth/auth_controller.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/picks/picks_repository.dart';
import 'package:connectme/features/picks/screens/daily_picks_screen.dart';
import 'package:connectme/shared/widgets/avatar.dart';
import 'package:dio/dio.dart' show RequestOptions;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';
import 'swipe_deck_test.dart' show png;

Map<String, dynamic> _full(String ref, String name) => {
      'ref': ref,
      'mode': 'open',
      'anonymous': false,
      'display_name': name,
      'age': 29,
      'photos': ['/media/photos/$ref'],
      'tags': ['jazz', 'hiking'],
    };

Map<String, dynamic> _veiled(String handle) => {
      'ref': handle,
      'mode': 'incognito',
      'anonymous': true,
      'photos': <String>[],
      'tags': ['jazz', 'chess'],
      'distance': 'within 5 km',
    };

Map<String, dynamic> _day({List<Map<String, dynamic>>? picks, String? hint, DateTime? nextAt}) => {
      'day': '2026-11-09',
      'next_at': (nextAt ?? DateTime.utc(2026, 11, 10, 6)).toIso8601String(),
      'hint': ?hint,
      'picks': picks ??
          [
            {'id': 'p1', 'state': 'new', 'card': _full('ana', 'Ana')},
            {'id': 'p2', 'state': 'new', 'card': _veiled('pick:p2')},
            {'id': 'p3', 'state': 'new', 'card': _full('cleo', 'Cleo')},
          ],
    };

/// A stand-in repository: answers from a prepared day and records every swipe.
class FakePicks extends PicksRepository {
  FakePicks(this.day) : super(fakeClient((o) async => Reply(404)));
  Map<String, dynamic> day;
  final List<(String, String)> swipes = [];
  Object? swipeError;
  bool matches = false;
  int loads = 0;
  Object? loadError;

  @override
  Future<PickDay> today() async {
    loads++;
    if (loadError != null) throw loadError!;
    return PickDay.fromJson(day);
  }

  @override
  Future<SwipeResult> swipe(String pickId, String action) async {
    swipes.add((pickId, action));
    if (swipeError != null) throw swipeError!;
    final picks = [for (final p in (day['picks'] as List)) Map<String, dynamic>.from(p as Map)];
    for (final p in picks) {
      if (p['id'] == pickId) p['state'] = action == 'like' ? (matches ? 'matched' : 'liked') : 'passed';
    }
    day = {...day, 'picks': picks};
    return SwipeResult(matched: matches && action == 'like', matchId: matches ? 'm1' : null);
  }
}

Future<FakePicks> _open(
  WidgetTester t, {
  Map<String, dynamic>? day,
  Size size = const Size(393, 2400),
  double textScale = 1,
  ThemeData? theme,
  List<String>? went,
  FakePicks? repo,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final fake = repo ?? FakePicks(day ?? _day());
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => const DailyPicksScreen()),
    for (final path in ['/profile/about', '/profile/edit', '/profile/premium'])
      GoRoute(
          path: path,
          builder: (_, _) {
            went?.add(path);
            return const Scaffold(body: Text('STUB'));
          }),
  ]);
  await t.pumpWidget(ProviderScope(
    retry: (_, _) => null, // tests should see an error at once
    overrides: [
      picksRepositoryProvider.overrideWithValue(fake),
      photoBytesProvider.overrideWith((ref, path) async => png),
    ],
    child: MaterialApp.router(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      routerConfig: router,
    ),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 600));
  return fake;
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 3));
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;

  group('what the server sends', () {
    test('a day is read with its picks, their states and the next time', () {
      final d = PickDay.fromJson(_day(hint: 'few_tags'));
      expect(d.day, '2026-11-09');
      expect(d.nextAt, DateTime.utc(2026, 11, 10, 6));
      expect(d.hint, 'few_tags');
      expect([for (final p in d.picks) p.id], ['p1', 'p2', 'p3']);
      expect(d.picks.first.card.displayName, 'Ana');
      expect(d.picks[1].card.anonymous, isTrue);
      expect(d.picks[1].card.photos, isEmpty);
    });

    test('a missing hint is no hint, and a missing list of picks is an empty one', () {
      expect(PickDay.fromJson({'day': 'd', 'next_at': '2026-11-10T06:00:00Z'}).hint, isNull);
      expect(PickDay.fromJson({'day': 'd', 'next_at': '2026-11-10T06:00:00Z'}).picks, isEmpty);
    });

    test('only a pick still open to a decision is "new"; a passed one is gone', () {
      Pick p(String s) => Pick(id: 'x', state: s, card: PublicProfile(ref: 'r', anonymous: false, mode: 'open'));
      expect(p('new').open, isTrue);
      for (final s in ['liked', 'superliked', 'matched']) {
        expect(p(s).open, isFalse, reason: s);
        expect(p(s).shown, isTrue, reason: s);
      }
      expect(p('passed').shown, isFalse);
    });
  });

  group('the repository', () {
    test('reads today from /picks/today', () async {
      final paths = <String>[];
      final repo = PicksRepository(fakeClient((o) async {
        paths.add('${o.method} ${o.path}');
        return Reply(200, _day());
      }));
      final d = await repo.today();
      expect(paths, ['GET /picks/today']);
      expect(d.picks, hasLength(3));
    });

    test('a swipe goes to the pick, names only the action, and never a member reference', () async {
      late RequestOptions seen;
      final repo = PicksRepository(fakeClient((o) async {
        seen = o;
        return Reply(200, {'matched': true, 'match_id': 'm9'});
      }));
      final r = await repo.swipe('p2', 'like');
      expect(seen.method, 'POST');
      expect(seen.path, '/picks/p2/swipe');
      expect(seen.data, {'action': 'like'});
      expect(r.matched, isTrue);
      expect(r.matchId, 'm9');
    });
  });

  group('the countdown', () {
    final now = DateTime.utc(2026, 11, 9, 12);
    test('says how long until the next picks, in plain words', () {
      expect(nextPicksIn(DateTime.utc(2026, 11, 10, 6), now), 'New picks in 18 h');
      expect(nextPicksIn(DateTime.utc(2026, 11, 9, 17, 20), now), 'New picks in 5 h 20 min');
      expect(nextPicksIn(DateTime.utc(2026, 11, 9, 12, 45), now), 'New picks in 45 min');
      expect(nextPicksIn(DateTime.utc(2026, 11, 9, 12, 0, 30), now), 'New picks in under a minute');
    });

    test('a time that has passed says the picks are due, not a negative time', () {
      expect(nextPicksIn(DateTime.utc(2026, 11, 9, 11), now), 'New picks are ready');
    });
  });

  group('the screen', () {
    testWidgets('shows each pick as a tile, with the next time', (t) async {
      await _open(t);
      for (final id in ['p1', 'p2', 'p3']) {
        expect(find.byKey(Key('pick_$id')), findsOneWidget, reason: id);
      }
      expect(find.text('Ana'), findsOneWidget);
      expect(find.text('Anonymous'), findsOneWidget);
      expect(find.byKey(const Key('picks_countdown')), findsOneWidget);
      await _end(t);
    });

    testWidgets('a pick that was passed is no longer shown', (t) async {
      final day = _day();
      (day['picks'] as List)[1] = {'id': 'p2', 'state': 'passed', 'card': _veiled('pick:p2')};
      await _open(t, day: day);
      expect(find.byKey(const Key('pick_p2')), findsNothing);
      expect(find.byKey(const Key('pick_p1')), findsOneWidget);
      await _end(t);
    });

    testWidgets('a pick already liked says so and has no Like or Pass buttons', (t) async {
      final day = _day();
      (day['picks'] as List)[0] = {'id': 'p1', 'state': 'liked', 'card': _full('ana', 'Ana')};
      await _open(t, day: day);
      expect(find.byKey(const Key('pick_state_p1')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('pick_state_p1')), matching: find.text('You liked')), findsOneWidget);
      expect(find.byKey(const Key('pick_like_p1')), findsNothing);
      expect(find.byKey(const Key('pick_pass_p1')), findsNothing);
      expect(find.byKey(const Key('pick_like_p3')), findsOneWidget);
      await _end(t);
    });

    testWidgets('Like sends a like for that pick and marks it', (t) async {
      final fake = await _open(t);
      await t.tap(find.byKey(const Key('pick_like_p1')));
      await t.pumpAndSettle();
      expect(fake.swipes, [('p1', 'like')]);
      expect(find.byKey(const Key('pick_like_p1')), findsNothing);
      expect(find.descendant(of: find.byKey(const Key('pick_state_p1')), matching: find.text('You liked')), findsOneWidget);
      await _end(t);
    });

    testWidgets('Pass sends a pass and the card goes away', (t) async {
      final fake = await _open(t);
      await t.tap(find.byKey(const Key('pick_pass_p3')));
      await t.pumpAndSettle();
      expect(fake.swipes, [('p3', 'pass')]);
      expect(find.byKey(const Key('pick_p3')), findsNothing);
      expect(find.byKey(const Key('pick_p1')), findsOneWidget);
      await _end(t);
    });

    testWidgets('a match opens the match screen', (t) async {
      final repo = FakePicks(_day())..matches = true;
      await _open(t, repo: repo);
      await t.tap(find.byKey(const Key('pick_like_p1')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('match_title')), findsOneWidget);
      await _end(t);
    });

    testWidgets('a like limit explains it and offers the plans; the pick stays', (t) async {
      final went = <String>[];
      final repo = FakePicks(_day())..swipeError = ApiException(402, "You have used today's likes");
      await _open(t, repo: repo, went: went);
      await t.tap(find.byKey(const Key('pick_like_p1')));
      await t.pumpAndSettle();
      expect(find.text("You have used today's likes"), findsOneWidget);
      expect(find.byKey(const Key('pick_like_p1')), findsOneWidget, reason: 'nothing was lost');
      await t.tap(find.text('See plans'));
      await t.pumpAndSettle();
      expect(went, ['/profile/premium']);
      await _end(t);
    });

    testWidgets('any other failure is shown, and the pick stays', (t) async {
      final repo = FakePicks(_day())..swipeError = ApiException(500, 'Something broke');
      await _open(t, repo: repo);
      await t.tap(find.byKey(const Key('pick_pass_p1')));
      await t.pumpAndSettle();
      expect(find.text('Something broke'), findsOneWidget);
      expect(find.byKey(const Key('pick_p1')), findsOneWidget);
      await _end(t);
    });

    testWidgets('tapping a tile opens the profile, which can decide too', (t) async {
      final fake = await _open(t);
      await t.tap(find.byKey(const Key('pick_p1')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('profile_sheet')), findsOneWidget);
      await t.tap(find.byKey(const Key('like')));
      await t.pumpAndSettle();
      expect(fake.swipes, [('p1', 'like')]);
      await _end(t);
    });

    testWidgets('an anonymous pick never asks for a photo', (t) async {
      final fetched = <String>[];
      final day = _day(picks: [
        {'id': 'p2', 'state': 'new', 'card': _veiled('pick:p2')}
      ]);
      t.view.physicalSize = const Size(393, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          picksRepositoryProvider.overrideWithValue(FakePicks(day)),
          photoBytesProvider.overrideWith((ref, path) async {
            fetched.add(path);
            return png;
          }),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const DailyPicksScreen()),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const Key('pick_p2')), findsOneWidget);
      expect(fetched, isEmpty);
      await _end(t);
    });
  });

  group('when there is nothing to show', () {
    testWidgets('no goal: says what is missing and goes to About you', (t) async {
      final went = <String>[];
      await _open(t, day: _day(picks: [], hint: 'no_goal'), went: went);
      expect(find.byKey(const Key('picks_empty')), findsOneWidget);
      await t.tap(find.byKey(const Key('picks_set_goal')));
      await t.pumpAndSettle();
      expect(went, ['/profile/about']);
      await _end(t);
    });

    testWidgets('too few interests: says so and goes to the editor', (t) async {
      final went = <String>[];
      await _open(t, day: _day(picks: [], hint: 'few_tags'), went: went);
      await t.tap(find.byKey(const Key('picks_add_interests')));
      await t.pumpAndSettle();
      expect(went, ['/profile/edit']);
      await _end(t);
    });

    testWidgets('nothing today and nothing to fix: says to come back, with the time', (t) async {
      await _open(t, day: _day(picks: []));
      expect(find.byKey(const Key('picks_empty')), findsOneWidget);
      expect(find.byKey(const Key('picks_set_goal')), findsNothing);
      expect(find.byKey(const Key('picks_add_interests')), findsNothing);
      expect(find.byKey(const Key('picks_countdown')), findsOneWidget);
      await _end(t);
    });

    testWidgets('every pick passed: the same quiet state, not a blank page', (t) async {
      final day = _day(picks: [
        {'id': 'p1', 'state': 'passed', 'card': _full('ana', 'Ana')}
      ]);
      await _open(t, day: day);
      expect(find.byKey(const Key('picks_empty')), findsOneWidget);
      await _end(t);
    });

    testWidgets('a failed load can be retried', (t) async {
      final repo = FakePicks(_day())..loadError = ApiException(503, 'offline');
      await _open(t, repo: repo);
      expect(find.text('Could not load'), findsOneWidget);
      repo.loadError = null;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pick_p1')), findsOneWidget);
      await _end(t);
    });
  });

  group('the way in', () {
    Future<List<String>> topPicksTab(WidgetTester t, {required bool on, Size size = const Size(393, 800), double textScale = 1}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final went = <String>[];
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: TopPicksList())),
        GoRoute(
            path: '/picks',
            builder: (_, _) {
              went.add('/picks');
              return const Scaffold(body: Text('STUB'));
            }),
      ]);
      await t.pumpWidget(ProviderScope(
        retry: (_, _) => null,
        overrides: [
          featuresProvider.overrideWith((ref) async => Features({'daily_picks': on})),
          topPicksProvider.overrideWith((ref) async => <TopPick>[]),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
          routerConfig: router,
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      return went;
    }

    testWidgets('with the switch off there is no way in', (t) async {
      await topPicksTab(t, on: false);
      expect(find.byKey(const Key('daily_picks_entry')), findsNothing);
      await _end(t);
    });

    testWidgets('with the switch on, one tap opens the daily picks', (t) async {
      final went = await topPicksTab(t, on: true);
      expect(find.byKey(const Key('daily_picks_entry')), findsOneWidget);
      await t.tap(find.byKey(const Key('daily_picks_entry')));
      await t.pumpAndSettle();
      expect(went, ['/picks']);
      await _end(t);
    });

    testWidgets('the row fits a 320 px phone at the largest text size', (t) async {
      await topPicksTab(t, on: true, size: const Size(320, 640), textScale: 2.4);
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('daily_picks_entry')), findsOneWidget);
      await _end(t);
    });

    testWidgets('the line under the title shows at normal size and gives way at large text', (t) async {
      await topPicksTab(t, on: true);
      expect(find.byKey(const Key('daily_picks_entry_note')), findsOneWidget);
      await _end(t);
      await topPicksTab(t, on: true, size: const Size(320, 640), textScale: 2.4);
      expect(find.byKey(const Key('daily_picks_entry_note')), findsNothing);
      expect(find.text("Today's picks"), findsOneWidget);
      await _end(t);
    });

    testWidgets('the route exists in the app', (t) async {
      final container = ProviderContainer(retry: (_, _) => null, overrides: [
        authControllerProvider.overrideWith(_SignedIn.new),
        apiClientProvider.overrideWithValue(fakeClient((o) async => Reply(200, _day()))),
        photoBytesProvider.overrideWith((ref, path) async => png),
      ]);
      addTearDown(container.dispose);
      final router = container.read(routerProvider);
      await t.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router)));
      router.go('/picks');
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(DailyPicksScreen), findsOneWidget);
      expect(find.byType(NotFoundScreen), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });
  });

  group('on a small phone and with large text', () {
    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      for (final scale in [1.0, 2.4]) {
        testWidgets('renders without overflow and keeps 48 px buttons (${scale}x, $name)', (t) async {
          await _open(t, size: const Size(320, 640), textScale: scale, theme: theme);
          expect(t.takeException(), isNull);
          await t.scrollUntilVisible(find.byKey(const Key('pick_like_p1')), 200, scrollable: find.byType(Scrollable).first);
          for (final k in ['pick_like_p1', 'pick_pass_p1']) {
            final size = t.getSize(find.byKey(Key(k)));
            expect(size.width, greaterThanOrEqualTo(48), reason: k);
            expect(size.height, greaterThanOrEqualTo(48), reason: k);
          }
          await _end(t);
        });
      }
    }
  });
}

class _SignedIn extends AuthController {
  @override
  AuthState build() => const AuthState(AuthStatus.signedIn);
}
