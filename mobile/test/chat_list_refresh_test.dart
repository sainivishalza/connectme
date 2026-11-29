// The chat list is only as fresh as its last fetch, so asking for a refresh
// must really ask the server again.
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/router/app_router.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/auth/auth_controller.dart';
import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/data/chat_repository.dart';
import 'package:connectme/features/chat/screens/chat_list_screen.dart';
import 'package:connectme/features/onboarding/welcome_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

class _SignedIn extends AuthController {
  @override
  AuthState build() => const AuthState(AuthStatus.signedIn);
}

Conversation _c(String id, String title) => Conversation(id: id, title: title, subtitle: '', isGroup: false);

void main() {
  testWidgets('pulling the list down fetches it again and shows a new chat', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var fetches = 0;
    final server = [_c('a', 'Asha')];
    final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const ChatListScreen())]);
    await t.pumpWidget(ProviderScope(
      overrides: [
        conversationsProvider.overrideWith((ref) async {
          fetches++;
          return List.of(server);
        }),
        startedChatsProvider.overrideWith((ref) async {
          final all = await ref.watch(conversationsProvider.future);
          return {for (final c in all) c.id};
        }),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ));
    await t.pumpAndSettle();
    expect(fetches, 1);
    expect(find.text('Asha'), findsOneWidget);

    server.add(_c('b', 'Quiet coffee'));
    await t.fling(find.text('Asha'), const Offset(0, 400), 1200);
    await t.pumpAndSettle();
    expect(fetches, 2, reason: 'the server is asked again');
    expect(find.text('Quiet coffee'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('opening the Chats tab fetches the list again', (t) async {
    resetOnboardingGateForTest();
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var fetches = 0;
    final container = ProviderContainer(retry: (_, _) => null, overrides: [
      authControllerProvider.overrideWith(_SignedIn.new),
      apiClientProvider.overrideWithValue(fakeClient((o) async => o.path == '/users/me'
          ? Reply(200, {'ref': 'r', 'mode': 'open', 'display_name': 'Sam', 'onboarded': true})
          : Reply(404))),
      realtimeProvider.overrideWithValue(null),
      conversationsProvider.overrideWith((ref) async {
        fetches++;
        return [_c('a', 'Asha')];
      }),
      startedChatsProvider.overrideWith((ref) async => {'a'}),
    ]);
    addTearDown(container.dispose);
    final router = container.read(routerProvider);
    await t.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router)));
    router.go('/discover');
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    Future<void> tab(int i) async {
      await t.tap(find.byKey(Key('nav_item_$i')));
      for (var k = 0; k < 4; k++) {
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    await tab(3);
    final first = fetches;
    expect(first, greaterThan(0));
    await tab(0);
    await tab(3);
    expect(fetches, first + 1, reason: 'a match made meanwhile must show up');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
  });
}
