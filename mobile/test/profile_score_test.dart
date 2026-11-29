import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/router/app_router.dart';
import 'package:connectme/core/router/not_found_screen.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/auth/auth_controller.dart';
import 'package:connectme/features/profile/screens/profile_score_screen.dart';
import 'package:connectme/features/profile/widgets/completeness_card.dart';
import 'package:connectme/features/profile/widgets/score_ring.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

const _all = [
  ('add_photo', 20),
  ('add_name', 5),
  ('add_more_photos', 5),
  ('write_intro', 10),
  ('write_bio', 10),
  ('pick_interests', 10),
  ('set_goal', 10),
  ('fill_lifestyle', 10),
  ('answer_prompts', 10),
  ('share_location', 5),
  ('verify_id', 5),
];

/// A /users/me body whose checklist has [done] steps finished, in the server's order.
Map<String, dynamic> meBody(Set<String> done, {bool withSteps = true}) {
  var percent = 0;
  for (final s in _all) {
    if (done.contains(s.$1)) percent += s.$2;
  }
  return {
    'ref': 'r1',
    'mode': 'open',
    'display_name': 'Ana',
    'age': 29,
    'tags': <String>[],
    'photos': <Map<String, dynamic>>[],
    'details': <String, dynamic>{},
    'prompts': <Map<String, dynamic>>[],
    'completeness': {
      'percent': percent,
      'next_steps': [for (final s in _all) if (!done.contains(s.$1)) s.$1],
      if (withSteps) 'steps': [for (final s in _all) {'key': s.$1, 'points': s.$2, 'done': done.contains(s.$1)}],
    },
  };
}

Future<void> pumpScreen(
  WidgetTester t,
  Map<String, dynamic> body, {
  double width = 390,
  double textScale = 1.0,
  bool dark = false,
  bool reducedMotion = false,
  Handler? handler,
}) async {
  t.view.physicalSize = Size(width, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => const ProfileScoreScreen()),
    GoRoute(path: '/profile/about', builder: (_, _) => const Scaffold(body: Text('ABOUT PAGE'))),
    GoRoute(path: '/profile/edit', builder: (_, _) => const Scaffold(body: Text('EDIT PAGE'))),
    GoRoute(path: '/profile/prompts', builder: (_, _) => const Scaffold(body: Text('PROMPTS PAGE'))),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(fakeClient(handler ?? (o) async => o.path == '/users/me' ? Reply(200, body) : Reply(404)))],
    child: MaterialApp.router(
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      routerConfig: router,
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: reducedMotion),
        child: child!,
      ),
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  group('the model', () {
    test('reads the checklist, and an older server without one gives an empty list', () {
      final c = Completeness.fromJson({
        'percent': 30,
        'next_steps': ['set_goal'],
        'steps': [
          {'key': 'add_photo', 'points': 20, 'done': true},
          {'key': 'set_goal', 'points': 10, 'done': false},
        ],
      });
      expect(c.steps.map((s) => (s.key, s.points, s.done)), [('add_photo', 20, true), ('set_goal', 10, false)]);
      expect(Completeness.fromJson({'percent': 30, 'next_steps': ['set_goal']}).steps, isEmpty);
    });

    test('every step has words, a reason and a button label', () {
      for (final s in _all) {
        expect(Completeness.stepText(s.$1), isNot(s.$1), reason: '${s.$1} has no title');
        expect(Completeness.stepWhy(s.$1), isNotEmpty, reason: '${s.$1} has no reason');
        expect(Completeness.stepAction(s.$1), isNotEmpty, reason: '${s.$1} has no button');
      }
    });

    test('the caption follows the score', () {
      expect(scoreCaption(0), 'A good place to start');
      expect(scoreCaption(29), 'A good place to start');
      expect(scoreCaption(30), 'Taking shape');
      expect(scoreCaption(59), 'Taking shape');
      expect(scoreCaption(60), 'Nearly there');
      expect(scoreCaption(89), 'Nearly there');
      expect(scoreCaption(90), 'Almost complete');
      expect(scoreCaption(99), 'Almost complete');
      expect(scoreCaption(100), 'Your profile is complete');
    });
  });

  group('a profile with no name', () {
    testWidgets('is asked for one, and sent to where the name is typed', (t) async {
      await pumpScreen(t, meBody({for (final s in _all) s.$1}.difference({'add_name'})));
      final next = find.byKey(const Key('score_next'));
      expect(find.descendant(of: next, matching: find.text('Add your name')), findsWidgets);
      await t.tap(find.descendant(of: next, matching: find.byType(FilledButton)));
      await t.pumpAndSettle();
      expect(find.text('EDIT PAGE'), findsOneWidget);
    });
  });

  group('the score screen', () {
    testWidgets('a big ring with the score, a caption, the next step and the whole checklist', (t) async {
      await pumpScreen(t, meBody({'add_photo', 'add_name', 'write_intro', 'write_bio', 'pick_interests'}));
      expect(find.byKey(const Key('score_number')), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('score_number'))).data, '55');
      expect(find.text('Taking shape'), findsOneWidget);
      expect(find.bySemanticsLabel('Profile score 55 out of 100'), findsOneWidget);
      // The first step that is not done is the suggestion.
      final next = find.byKey(const Key('score_next'));
      expect(find.descendant(of: next, matching: find.text('Add at least three photos')), findsOneWidget);
      expect(find.descendant(of: next, matching: find.text('+5')), findsOneWidget);
      expect(find.descendant(of: next, matching: find.text('Add photos')), findsOneWidget);
      expect(find.descendant(of: next, matching: find.text('Not now')), findsOneWidget);
      // Every step is in the checklist.
      await t.scrollUntilVisible(find.byKey(const Key('score_step_verify_id')), 200);
      for (final s in _all) {
        expect(find.byKey(Key('score_step_${s.$1}')), findsOneWidget, reason: s.$1);
      }
    });

    testWidgets('done steps are struck through with a tick; pending steps show what they are worth', (t) async {
      await pumpScreen(t, meBody({'add_photo'}));
      await t.scrollUntilVisible(find.byKey(const Key('score_step_verify_id')), 200);
      final done = find.byKey(const Key('score_step_add_photo'));
      expect(find.descendant(of: done, matching: find.byIcon(Icons.check_circle)), findsOneWidget);
      final title = t.widget<Text>(find.descendant(of: done, matching: find.text('Add your first photo')));
      expect(title.style?.decoration, TextDecoration.lineThrough);
      expect(find.descendant(of: done, matching: find.text('+20')), findsNothing, reason: 'a finished step shows no points');
      final pending = find.byKey(const Key('score_step_write_bio'));
      expect(find.descendant(of: pending, matching: find.text('+10')), findsOneWidget);
      expect(find.descendant(of: pending, matching: find.byIcon(Icons.check_circle)), findsNothing);
      expect(t.widget<Text>(find.descendant(of: pending, matching: find.text('Tell people a little about you'))).style?.decoration, isNot(TextDecoration.lineThrough));
    });

    testWidgets('the main button goes to where the step is done', (t) async {
      await pumpScreen(t, meBody({'add_photo', 'add_name', 'add_more_photos', 'write_intro', 'write_bio', 'pick_interests'}));
      expect(find.descendant(of: find.byKey(const Key('score_next')), matching: find.text('Say what you are looking for')), findsOneWidget);
      await t.tap(find.descendant(of: find.byKey(const Key('score_next')), matching: find.byType(FilledButton)));
      await t.pumpAndSettle();
      expect(find.text('ABOUT PAGE'), findsOneWidget);
    });

    testWidgets('"Not now" moves to the next suggestion, and when all are skipped the card goes away', (t) async {
      await pumpScreen(t, meBody({for (final s in _all) s.$1}.difference({'write_bio', 'answer_prompts'})));
      final next = find.byKey(const Key('score_next'));
      expect(find.descendant(of: next, matching: find.text('Tell people a little about you')), findsOneWidget);
      await t.tap(find.descendant(of: next, matching: find.text('Not now')));
      await t.pumpAndSettle();
      expect(find.descendant(of: next, matching: find.text('Answer two prompts')), findsOneWidget);
      await t.tap(find.descendant(of: next, matching: find.text('Not now')));
      await t.pumpAndSettle();
      expect(next, findsNothing);
      expect(find.byKey(const Key('score_skipped_all')), findsOneWidget);
      await t.scrollUntilVisible(find.byKey(const Key('score_step_verify_id')), 200);
      expect(find.byKey(const Key('score_step_write_bio')), findsOneWidget, reason: 'skipped steps stay in the checklist');
    });

    testWidgets('a complete profile has a full ring, no suggestion and every step ticked', (t) async {
      await pumpScreen(t, meBody({for (final s in _all) s.$1}));
      expect(find.text('Your profile is complete'), findsOneWidget);
      expect(find.byKey(const Key('score_next')), findsNothing);
      expect(find.byKey(const Key('score_skipped_all')), findsNothing);
      await t.scrollUntilVisible(find.byKey(const Key('score_step_verify_id')), 200);
      expect(find.byIcon(Icons.check_circle), findsNWidgets(11));
    });

    testWidgets('a server without the checklist still works: the pending steps, no points', (t) async {
      await pumpScreen(t, meBody({'add_photo'}, withSteps: false));
      expect(find.byKey(const Key('score_next')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('score_next')), matching: find.textContaining('+')), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('a failed load says so and can try again', (t) async {
      var broken = true;
      await pumpScreen(t, const {}, handler: (o) async => broken ? Reply(500, {'error': 'internal error'}) : Reply(200, meBody({'add_photo'})));
      expect(find.byKey(const Key('score_number')), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
      broken = false;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('score_number')), findsOneWidget);
    });
  });

  group('the ring', () {
    testWidgets('with reduced motion the ring is at the score on the very first frame', (t) async {
      await t.pumpWidget(const MaterialApp(home: MediaQuery(data: MediaQueryData(disableAnimations: true), child: Scaffold(body: Center(child: ScoreRing(percent: 30))))));
      final p = t.widget<CustomPaint>(find.byKey(const Key('score_ring_paint'))).painter! as ScoreRingPainter;
      expect(p.value, closeTo(0.3, 0.0001), reason: 'no animation to wait for');
    });

    testWidgets('moves while it settles when motion is allowed', (t) async {
      t.view.physicalSize = const Size(390, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: ScoreRing(percent: 80)))));
      final first = t.widget<CustomPaint>(find.byKey(const Key('score_ring_paint'))).painter! as ScoreRingPainter;
      expect(first.value, lessThan(0.8));
      await t.pumpAndSettle();
      final last = t.widget<CustomPaint>(find.byKey(const Key('score_ring_paint'))).painter! as ScoreRingPainter;
      expect(last.value, closeTo(0.8, 0.0001));
    });

    test('the painter repaints only when the value or colours change', () {
      const a = ScoreRingPainter(value: 0.5, track: Colors.grey, color: Colors.red, strokeWidth: 12);
      expect(a.shouldRepaint(const ScoreRingPainter(value: 0.5, track: Colors.grey, color: Colors.red, strokeWidth: 12)), isFalse);
      expect(a.shouldRepaint(const ScoreRingPainter(value: 0.6, track: Colors.grey, color: Colors.red, strokeWidth: 12)), isTrue);
      expect(a.shouldRepaint(const ScoreRingPainter(value: 0.5, track: Colors.grey, color: Colors.blue, strokeWidth: 12)), isTrue);
    });
  });

  group('layout', () {
    for (final width in [320.0, 360.0, 430.0]) {
      for (final scale in [1.0, 1.5, 2.0]) {
        for (final dark in [false, true]) {
          testWidgets('no overflow at $width px, ${scale}x text, ${dark ? 'dark' : 'light'}', (t) async {
            await pumpScreen(t, meBody({'add_photo'}), width: width, textScale: scale, dark: dark);
            await t.scrollUntilVisible(find.byKey(const Key('score_step_verify_id')), 200);
            expect(t.takeException(), isNull);
          });
        }
      }
    }
  });

  group('how members get here', () {
    testWidgets('the card on My profile still goes to the next step, and a second link opens the whole score', (t) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: CompletenessCard(completeness: Completeness(percent: 45, nextSteps: ['set_goal', 'answer_prompts'])))),
        GoRoute(path: '/profile/about', builder: (_, _) => const Scaffold(body: Text('ABOUT PAGE'))),
        GoRoute(path: '/profile/score', builder: (_, _) => const Scaffold(body: Text('SCORE PAGE'))),
      ]);
      await t.pumpWidget(MaterialApp.router(routerConfig: router));
      await t.pumpAndSettle();
      expect(find.text('See your score'), findsOneWidget);
      await t.tap(find.byKey(const Key('completeness_all')));
      await t.pumpAndSettle();
      expect(find.text('SCORE PAGE'), findsOneWidget);
      router.go('/');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('completeness')));
      await t.pumpAndSettle();
      expect(find.text('ABOUT PAGE'), findsOneWidget);
    });

    testWidgets('the route exists in the app', (t) async {
      final container = ProviderContainer(overrides: [
        authControllerProvider.overrideWith(_SignedIn.new),
        apiClientProvider.overrideWithValue(fakeClient((o) async => Reply(200, meBody({'add_photo'})))),
      ]);
      addTearDown(container.dispose);
      final router = container.read(routerProvider);
      await t.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router)));
      router.go('/profile/score');
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(ProfileScoreScreen), findsOneWidget);
      expect(find.byType(NotFoundScreen), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  });
}

class _SignedIn extends AuthController {
  @override
  AuthState build() => const AuthState(AuthStatus.signedIn);
}
