import 'package:connectme/core/network/token_store.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/auth/screens/login_screen.dart';
import 'package:connectme/features/auth/screens/register_screen.dart';
import 'package:connectme/features/onboarding/welcome_screen.dart';
import 'package:connectme/shared/widgets/brand_hero.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

Future<void> _pump(WidgetTester t, Widget screen, {ThemeData? theme, double textScale = 1, Size size = const Size(400, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final tokens = MemoryTokenStore();
  final client = fakeClient((o) async {
    if (o.path == '/users/me') {
      return Reply(200, {
        'ref': 'r', 'mode': 'open', 'display_name': 'Sam', 'onboarded': false,
        'completeness': {'percent': 40, 'next_steps': ['add_photo']},
      });
    }
    return Reply(404);
  }, tokens: tokens);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => screen),
    GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('LOGIN'))),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(client), tokenStoreProvider.overrideWithValue(tokens)],
    child: MaterialApp.router(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      routerConfig: router,
    ),
  ));
  await t.pump();
  await t.pump(const Duration(seconds: 1));
}

void main() {
  group('register', () {
    testWidgets('sits on the same plain page as sign-in and keeps its fields', (t) async {
      await _pump(t, const RegisterScreen());
      expect(find.byType(PageSurface), findsOneWidget);
      for (final k in ['email', 'password', 'dob', 'register', 'adults_note']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
    });

    testWidgets('the password can be shown and hidden', (t) async {
      await _pump(t, const RegisterScreen());
      bool hidden() => t.widget<EditableText>(find.descendant(of: find.byKey(const Key('password')), matching: find.byType(EditableText))).obscureText;
      expect(hidden(), isTrue);
      await t.tap(find.byKey(const Key('toggle_password')));
      await t.pump();
      expect(hidden(), isFalse);
      await t.tap(find.byKey(const Key('toggle_password')));
      await t.pump();
      expect(hidden(), isTrue);
    });

    testWidgets('an empty form shows what is missing, including the age', (t) async {
      await _pump(t, const RegisterScreen());
      await t.ensureVisible(find.byKey(const Key('register')));
      await t.tap(find.byKey(const Key('register')));
      await t.pump();
      expect(find.text('You must be 18 or older'), findsOneWidget);
    });

    testWidgets('back goes to sign-in', (t) async {
      await _pump(t, const RegisterScreen());
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('LOGIN'), findsOneWidget);
    });

    testWidgets('is centered and no wider than a phone column on a wide screen', (t) async {
      await _pump(t, const RegisterScreen(), size: const Size(1200, 900));
      expect(t.getSize(find.byKey(const Key('email'))).width, lessThanOrEqualTo(420));
    });
  });

  group('sign-in', () {
    testWidgets('offers sign in, create an account and appeal', (t) async {
      await _pump(t, const LoginScreen());
      for (final k in ['email', 'password', 'login', 'create_account', 'appeal_link']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
    });
  });

  group('welcome', () {
    testWidgets('each step has its emblem, and Skip stays reachable', (t) async {
      await _pump(t, const WelcomeScreen());
      expect(find.byKey(const Key('welcome_emblem')), findsOneWidget);
      await t.tap(find.byKey(const Key('welcome_next')));
      await t.pumpAndSettle();
      expect(find.text('Step 2 of 5'), findsOneWidget);
      expect(find.byKey(const Key('welcome_emblem')), findsOneWidget);
      expect(find.byKey(const Key('skip_all')), findsOneWidget);
    });

    testWidgets('progress fills as you go', (t) async {
      await _pump(t, const WelcomeScreen());
      BoxDecoration dot(int k) => t.widget<AnimatedContainer>(find.byKey(Key('dot_$k'))).decoration! as BoxDecoration;
      final filled = AppTheme.light().colorScheme.secondary;
      expect(dot(0).color, filled);
      expect(dot(1).color, isNot(filled));
      await t.tap(find.byKey(const Key('welcome_next')));
      await t.pumpAndSettle();
      expect(dot(1).color, filled);
      expect(dot(2).color, isNot(filled));
    });
  });

  group('in both themes at the largest text size, on a small phone', () {
    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      for (final (label, screen) in <(String, Widget)>[('register', const RegisterScreen()), ('sign-in', const LoginScreen()), ('welcome', const WelcomeScreen())]) {
        testWidgets('$label ($name)', (t) async {
          await _pump(t, screen, theme: theme, textScale: 2.4, size: const Size(360, 640));
          expect(t.takeException(), isNull);
        });
      }
    }
  });
}
