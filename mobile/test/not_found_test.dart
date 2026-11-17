import 'package:connectme/core/router/app_router.dart';
import 'package:connectme/core/router/not_found_screen.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/auth/auth_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _SignedIn extends AuthController {
  @override
  AuthState build() => const AuthState(AuthStatus.signedIn);
}

void main() {
  testWidgets('an address the app has no page for shows a friendly page, not the router error', (t) async {
    final container = ProviderContainer(overrides: [authControllerProvider.overrideWith(_SignedIn.new)]);
    addTearDown(container.dispose);
    final router = container.read(routerProvider);
    await t.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ));
    router.go('/profile/not-a-page');
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(NotFoundScreen), findsOneWidget);
    expect(find.text("That page isn't here"), findsOneWidget);
    expect(find.textContaining('GoException'), findsNothing, reason: 'never show the framework error to a person');
    expect(find.textContaining('/profile/not-a-page'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('"Go to the app" leaves the page', (t) async {
    final went = <String>[];
    final router = GoRouter(initialLocation: '/lost', routes: [
      GoRoute(path: '/lost', builder: (_, _) => const NotFoundScreen()),
      GoRoute(path: '/', builder: (_, _) {
        went.add('home');
        return const Scaffold(body: Text('HOME'));
      }),
    ]);
    await t.pumpWidget(MaterialApp.router(theme: AppTheme.light(), routerConfig: router));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('not_found_home')));
    await t.pumpAndSettle();
    expect(went, ['home']);
  });
}
