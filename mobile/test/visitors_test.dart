import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/payments/payments_repository.dart';
import 'package:connectme/features/profile/profile_repository.dart';
import 'package:connectme/features/profile/screens/profile_screen.dart';
import 'package:connectme/features/profile/screens/visitors_screen.dart';
import 'package:connectme/features/profile/visitors_repository.dart';
import 'package:dio/dio.dart' show RequestOptions;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

Map<String, dynamic> _visitor(String name, String visited) => {
  'ref': 'ref-$name',
  'anonymous': false,
  'mode': 'open',
  'display_name': name,
  'age': 30,
  'tags': <String>[],
  'visited': visited,
};

void main() {
  group('what the server says', () {
    test('a visitor is a person and how recently they came', () {
      final v = VisitorsView.fromJson({
        'enabled': true,
        'results': [
          _visitor('Maya', 'today'),
          _visitor('Noor', 'week'),
          _visitor('Ola', 'earlier'),
        ],
      });
      expect(v.enabled, isTrue);
      expect(v.visitors.map((e) => e.profile.title), ['Maya', 'Noor', 'Ola']);
      expect(v.visitors.map((e) => e.visitedText), [
        'Visited today',
        'Visited this week',
        'Visited earlier',
      ]);
    });

    test(
      'a step the app does not know says nothing, and a missing list is empty',
      () {
        final v = VisitorsView.fromJson({
          'enabled': true,
          'results': [_visitor('Maya', 'yesterday')],
        });
        expect(v.visitors.single.visitedText, '');
        final none = VisitorsView.fromJson({'enabled': false});
        expect(none.enabled, isFalse);
        expect(none.visitors, isEmpty);
      },
    );

    test('your own choice defaults to not showing, and follows the server', () {
      expect(
        OwnProfile.fromJson({'ref': 'r', 'mode': 'open'}).showVisits,
        isFalse,
      );
      expect(
        OwnProfile.fromJson({'ref': 'r', 'mode': 'open', 'show_visits': true})
            .showVisits,
        isTrue,
      );
    });
  });

  group('the Visitors screen', () {
    Future<List<RequestOptions>> pump(
      WidgetTester t, {
      required bool enabled,
      List<Map<String, dynamic>> results = const [],
      int failures = 0,
    }) async {
      t.view.physicalSize = const Size(800, 2000);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final requests = <RequestOptions>[];
      var on = enabled;
      var failsLeft = failures;
      final client = fakeClient((o) async {
        requests.add(o);
        if (o.method == 'PUT' && o.path == '/users/me/visits') {
          on = (o.data as Map)['show'] as bool;
          return Reply(200, {'ref': 'r', 'mode': 'open', 'show_visits': on});
        }
        if (o.method == 'GET' && o.path == '/users/me/visitors') {
          if (failsLeft > 0) {
            failsLeft--;
            return Reply(500, {'error': 'boom'});
          }
          return Reply(200, {
            'enabled': on,
            'results': on ? results : <Object>[],
          });
        }
        return Reply(404, {'error': 'unexpected ${o.method} ${o.path}'});
      });
      await t.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [apiClientProvider.overrideWithValue(client)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const VisitorsScreen(),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      return requests;
    }

    testWidgets('lists who came and how recently', (t) async {
      await pump(
        t,
        enabled: true,
        results: [_visitor('Maya', 'today'), _visitor('Noor', 'week')],
      );
      expect(find.text('Maya'), findsOneWidget);
      expect(find.text('Noor'), findsOneWidget);
      expect(find.text('Visited today'), findsOneWidget);
      expect(find.text('Visited this week'), findsOneWidget);
    });

    testWidgets('says plainly when nobody has visited', (t) async {
      await pump(t, enabled: true);
      expect(find.text('No visitors yet'), findsOneWidget);
    });

    testWidgets(
      'when you have not turned visits on, it says how it works and offers to turn it on',
      (t) async {
        final requests = await pump(
          t,
          enabled: false,
          results: [_visitor('Maya', 'today')],
        );
        expect(
          find.textContaining('both'),
          findsWidgets,
          reason: 'it has to say that this works both ways',
        );
        expect(find.text('Maya'), findsNothing);
        await t.tap(find.byKey(const Key('turn_on_visits')));
        await t.pumpAndSettle();
        final put = requests
            .where((r) => r.method == 'PUT' && r.path == '/users/me/visits')
            .toList();
        expect(put, hasLength(1));
        expect((put.single.data as Map)['show'], true);
        expect(
          find.text('Maya'),
          findsOneWidget,
          reason: 'the list is fetched again once it is on',
        );
      },
    );

    testWidgets('a failed load says so and can be retried', (t) async {
      await pump(
        t,
        enabled: true,
        results: [_visitor('Maya', 'today')],
        failures: 1,
      );
      expect(find.text('Maya'), findsNothing);
      expect(find.text('Could not load'), findsOneWidget);
      await t.tap(find.byType(OutlinedButton));
      await t.pumpAndSettle();
      expect(find.text('Maya'), findsOneWidget);
    });
  });

  group('in Profile', () {
    Future<(List<RequestOptions>, List<String>)> pumpProfile(
      WidgetTester t, {
      bool show = false,
    }) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final requests = <RequestOptions>[];
      final went = <String>[];
      final client = fakeClient((o) async {
        requests.add(o);
        if (o.method == 'PUT' && o.path == '/users/me/visits') {
          return Reply(200, {
            'ref': 'r',
            'mode': 'open',
            'show_visits': (o.data as Map)['show'],
          });
        }
        return Reply(404, {'error': 'unexpected ${o.method} ${o.path}'});
      });
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const ProfileScreen()),
          GoRoute(
            path: '/profile/visitors',
            builder: (_, _) {
              went.add('/profile/visitors');
              return const Scaffold(body: Text('STUB'));
            },
          ),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(client),
            meProvider.overrideWith(
              (ref) async => OwnProfile(
                ref: 'r',
                mode: 'open',
                displayName: 'Maya',
                age: 29,
                showVisits: show,
              ),
            ),
            accountProvider.overrideWith(
              (ref) async => Account.fromJson({'coins': 0, 'tier': ''}),
            ),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await t.pump();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.byKey(const Key('tab_privacy')));
      await t.pumpAndSettle();
      return (requests, went);
    }

    testWidgets(
      'the switch is off by default and turning it on tells the server',
      (t) async {
        final (requests, _) = await pumpProfile(t);
        final sw = find.byKey(const Key('show_visits'));
        await t.scrollUntilVisible(
          sw,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await t.ensureVisible(sw);
        await t.pump();
        expect(t.widget<SwitchListTile>(sw).value, isFalse);
        await t.tap(sw);
        await t.pumpAndSettle();
        final put = requests
            .where((r) => r.method == 'PUT' && r.path == '/users/me/visits')
            .toList();
        expect(put, hasLength(1));
        expect((put.single.data as Map)['show'], true);
      },
    );

    testWidgets('a saved "on" shows as on', (t) async {
      await pumpProfile(t, show: true);
      final sw = find.byKey(const Key('show_visits'));
      await t.scrollUntilVisible(
        sw,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(sw);
      await t.pump();
      expect(t.widget<SwitchListTile>(sw).value, isTrue);
    });

    testWidgets(
      'the switch says it works both ways and what turning it off does',
      (t) async {
        await pumpProfile(t);
        final sw = find.byKey(const Key('show_visits'));
        await t.scrollUntilVisible(
          sw,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await t.ensureVisible(sw);
        await t.pump();
        expect(find.textContaining('who visited'), findsOneWidget);
        expect(find.textContaining('deleted'), findsOneWidget);
      },
    );

    testWidgets('there is a way to open the list', (t) async {
      final (_, went) = await pumpProfile(t);
      final row = find.byKey(const Key('visitors'));
      await t.scrollUntilVisible(
        row,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(row);
      await t.pump();
      await t.tap(row);
      await t.pumpAndSettle();
      expect(went, ['/profile/visitors']);
    });
  });
}
