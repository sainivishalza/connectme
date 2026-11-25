import 'package:connectme/core/providers.dart';
import 'package:connectme/core/router/app_router.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/auth/auth_controller.dart';
import 'package:connectme/features/onboarding/welcome_screen.dart';
import 'package:connectme/features/profile/screens/about_you_screen.dart';
import 'package:connectme/features/profile/screens/edit_profile_screen.dart';
import 'package:connectme/features/profile/screens/prompts_screen.dart';
import 'package:connectme/features/quiz/screens/compat_quiz_screen.dart';
import 'package:connectme/shared/widgets/avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'swipe_deck_test.dart' show png;

class _SignedIn extends AuthController {
  @override
  AuthState build() => const AuthState(AuthStatus.signedIn);
}

/// The welcome is pushed above the bottom-bar shell, and its steps open screens that live inside
/// the shell. On a real phone that pushed the shell a second time and the app showed a red error
/// ("GlobalKey used multiple times", "!keyReservation.contains(key)"). The other welcome tests use a
/// flat router, so they could not see it; this one uses the app's own.
void main() {
  testWidgets('a welcome step opens its screen from above the shell without an error', (t) async {
    resetOnboardingGateForTest();
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final container = ProviderContainer(retry: (_, _) => null, overrides: [
      authControllerProvider.overrideWith(_SignedIn.new),
      apiClientProvider.overrideWithValue(fakeClient((o) async {
        if (o.path == '/users/me') {
          return Reply(200, {
            'ref': 'r', 'mode': 'open', 'display_name': 'Sam', 'onboarded': false,
            'completeness': {'percent': 40, 'next_steps': ['add_photo']},
          });
        }
        return Reply(404);
      })),
      photoBytesProvider.overrideWith((ref, path) async => png),
    ]);
    addTearDown(container.dispose);
    final router = container.read(routerProvider);
    await t.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router)));
    router.go('/discover');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('welcome_title')), findsOneWidget, reason: 'a new member is sent to the welcome');

    // Every step that opens a screen of the app (photos, about you, a prompt, the quiz).
    final screens = <Type>[EditProfileScreen, AboutYouScreen, PromptsScreen, CompatQuizScreen];
    for (var i = 0; i < screens.length; i++) {
      expect(find.text('Step ${i + 1} of 5'), findsOneWidget);
      await t.tap(find.byKey(const Key('welcome_do')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'opening step ${i + 1} must not break the navigator');
      expect(find.byType(screens[i]), findsOneWidget, reason: 'step ${i + 1} opens its screen');
      router.pop(); // back to the welcome, which moves on to the next step
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
    expect(find.text('Step 5 of 5'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });
}
