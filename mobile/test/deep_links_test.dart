import 'package:connectme/core/router/app_router.dart';
import 'package:connectme/core/router/deep_links.dart';
import 'package:connectme/features/auth/auth_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _id = '3bd546a9-10b4-436f-bdd7-d3eb5a0a39fc';

void main() {
  group('which links open something', () {
    String? t(String url) => deepLinkTarget(Uri.parse(url));

    test('the main screens', () {
      expect(t('connectme://app'), '/discover');
      expect(t('connectme://app/'), '/discover');
      for (final s in ['discover', 'hotel', 'groups', 'chats', 'profile', 'safety']) {
        expect(t('connectme://app/$s'), '/$s', reason: s);
      }
    });

    test('a conversation, one-to-one or group', () {
      expect(t('connectme://app/chats/$_id'), '/chats/$_id?group=0');
      expect(t('connectme://app/chats/$_id?group=1'), '/chats/$_id?group=1');
      expect(t('connectme://app/chats/$_id?group=banana'), '/chats/$_id?group=0');
    });

    test('a group, and the plan and coin pages', () {
      expect(t('connectme://app/groups/$_id'), '/groups/$_id');
      expect(t('connectme://app/profile/premium'), '/profile/premium');
      expect(t('connectme://app/profile/coins'), '/profile/coins');
    });

    test('an id that is not an id is refused, so a link cannot smuggle in a path', () {
      expect(t('connectme://app/chats/not-an-id'), isNull);
      expect(t('connectme://app/chats/..%2F..%2Fsettings'), isNull);
      expect(t('connectme://app/chats/$_id/extra'), isNull);
      expect(t('connectme://app/groups/$_id%0a'), isNull);
    });

    test('screens that are not on the list cannot be opened from outside', () {
      for (final s in ['design', 'gallery', 'welcome', 'login', 'settings/app-lock', 'profile/edit', 'live/broadcast', 'call', 'invest', 'profile/verify-id']) {
        expect(t('connectme://app/$s'), isNull, reason: s);
      }
    });

    test('only our own scheme and host', () {
      expect(t('https://app/chats/$_id'), isNull);
      expect(t('evil://app/chats/$_id'), isNull);
      expect(t('connectme://elsewhere/chats/$_id'), isNull);
    });
  });

  group('signed in or out', () {
    String? go(LinkRedirector r, AuthStatus s, String url) => r(s, Uri.parse(url), redirectFor);

    test('signed in, a link goes straight there', () {
      expect(go(LinkRedirector(), AuthStatus.signedIn, 'connectme://app/chats/$_id'), '/chats/$_id?group=0');
    });

    test('signed in, a link we do not open lands on Discover', () {
      expect(go(LinkRedirector(), AuthStatus.signedIn, 'connectme://app/design'), '/discover');
    });

    test('signed out, the link waits and the person is asked to sign in', () {
      final r = LinkRedirector();
      expect(go(r, AuthStatus.signedOut, 'connectme://app/chats/$_id'), '/login');
      expect(r.pending, '/chats/$_id?group=0');
    });

    test('while the session is still being checked, the link waits too', () {
      final r = LinkRedirector();
      expect(go(r, AuthStatus.unknown, 'connectme://app/hotel'), '/');
      expect(r.pending, '/hotel');
    });

    test('after signing in, the person arrives where the link pointed, once', () {
      final r = LinkRedirector();
      go(r, AuthStatus.signedOut, 'connectme://app/chats/$_id');
      expect(go(r, AuthStatus.signedIn, '/login'), '/chats/$_id?group=0');
      expect(r.pending, isNull);
      expect(go(r, AuthStatus.signedIn, '/login'), '/discover', reason: 'the link is used up');
    });

    test('ordinary navigation is untouched', () {
      final r = LinkRedirector();
      expect(go(r, AuthStatus.signedIn, '/chats/x'), isNull);
      expect(go(r, AuthStatus.signedOut, '/chats/x'), '/login');
      expect(r.pending, isNull, reason: 'an in-app route is not a link');
    });
  });

  group('go_router hands the link over as it arrives', () {
    // The whole feature rests on the router giving the redirect the full link,
    // scheme included, so this checks it against the real package.
    Future<(GoRouter, List<String>)> pump(WidgetTester t, String start, AuthStatus Function() status, LinkRedirector links) async {
      final seen = <String>[];
      final router = GoRouter(
        initialLocation: start,
        redirect: (c, s) => links(status(), s.uri, redirectFor),
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('splash')),
          GoRoute(path: '/login', builder: (_, _) => const Text('login')),
          GoRoute(path: '/discover', builder: (_, _) => const Text('discover')),
          GoRoute(
            path: '/chats/:id',
            builder: (_, s) {
              seen.add('${s.pathParameters['id']}|${s.uri.queryParameters['group']}');
              return const Text('chat');
            },
          ),
        ],
      );
      await t.pumpWidget(MaterialApp.router(routerConfig: router));
      await t.pumpAndSettle();
      return (router, seen);
    }

    testWidgets('a link opened while signed in lands on the chat', (t) async {
      final (_, seen) = await pump(t, 'connectme://app/chats/$_id?group=1', () => AuthStatus.signedIn, LinkRedirector());
      expect(find.text('chat'), findsOneWidget);
      expect(seen, ['$_id|1']);
    });

    testWidgets('a link opened while signed out goes to sign-in and is followed afterwards', (t) async {
      var status = AuthStatus.signedOut;
      final links = LinkRedirector();
      final (router, seen) = await pump(t, 'connectme://app/chats/$_id', () => status, links);
      expect(find.text('login'), findsOneWidget);
      status = AuthStatus.signedIn;
      router.go('/login'); // what happens when the session starts and the router re-checks
      await t.pumpAndSettle();
      expect(find.text('chat'), findsOneWidget);
      expect(seen, ['$_id|0']);
    });

    testWidgets('a link we do not open lands on Discover', (t) async {
      await pump(t, 'connectme://app/design', () => AuthStatus.signedIn, LinkRedirector());
      expect(find.text('discover'), findsOneWidget);
    });
  });
}
