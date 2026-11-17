import 'package:connectme/core/models.dart';
import 'package:dio/dio.dart' show RequestOptions;
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/widgets/profile_card.dart';
import 'package:connectme/features/discovery/widgets/profile_tile.dart';
import 'package:connectme/features/payments/payments_repository.dart';
import 'package:connectme/features/profile/profile_repository.dart';
import 'package:connectme/features/profile/screens/profile_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

PublicProfile _person({String active = '', bool anonymous = false}) =>
    PublicProfile.fromJson({
      'ref': 'r1',
      'anonymous': anonymous,
      'mode': anonymous ? 'incognito' : 'open',
      'display_name': anonymous ? '' : 'Maya',
      'age': 29,
      'distance': 'within 2 km',
      'tags': <String>[],
      if (active.isNotEmpty) 'active': active,
    });

Future<void> _pump(WidgetTester t, Widget child) async {
  t.view.physicalSize = const Size(800, 2400);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await t.pump();
}

void main() {
  group('what the server says', () {
    test('a card carries how recently the person was active, or nothing', () {
      expect(_person(active: 'today').active, 'today');
      expect(_person().active, '');
    });

    test(
      'it is said in two plain phrases, and never for an anonymous card',
      () {
        expect(_person(active: 'today').activeText, 'Active today');
        expect(_person(active: 'week').activeText, 'Active this week');
        expect(_person().activeText, '');
        expect(
          _person(active: 'yesterday').activeText,
          '',
          reason: 'a value the app does not know says nothing',
        );
        expect(
          _person(active: 'today', anonymous: true).activeText,
          '',
          reason: 'the server never sends it for anonymous cards, and the app would not show it if it did',
        );
      },
    );

    test('your own choice defaults to showing, and follows the server', () {
      expect(
        OwnProfile.fromJson({'ref': 'r', 'mode': 'open'}).showLastSeen,
        isTrue,
      );
      expect(
        OwnProfile.fromJson({
          'ref': 'r',
          'mode': 'open',
          'show_last_seen': false,
        }).showLastSeen,
        isFalse,
      );
    });
  });

  group('on a card', () {
    testWidgets('the full profile shows it', (t) async {
      await _pump(t, ProfileCard(profile: _person(active: 'today')));
      expect(find.text('Active today'), findsOneWidget);
    });

    testWidgets('the full profile says nothing when the server did not', (
      t,
    ) async {
      await _pump(t, ProfileCard(profile: _person()));
      expect(find.textContaining('Active'), findsNothing);
    });

    testWidgets('the photo tile shows it', (t) async {
      await _pump(
        t,
        SizedBox(
          width: 200,
          height: 250,
          child: ProfileTile(profile: _person(active: 'week')),
        ),
      );
      expect(find.text('Active this week'), findsOneWidget);
    });

    testWidgets('the photo tile says nothing for an anonymous card', (t) async {
      await _pump(
        t,
        SizedBox(
          width: 200,
          height: 250,
          child: ProfileTile(
            profile: _person(active: 'today', anonymous: true),
          ),
        ),
      );
      expect(find.textContaining('Active'), findsNothing);
    });
  });

  group('the switch', () {
    Future<List<RequestOptions>> pumpProfile(
      WidgetTester t, {
      bool show = true,
    }) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final requests = <RequestOptions>[];
      final client = fakeClient((o) async {
        requests.add(o);
        if (o.method == 'PUT' && o.path == '/users/me/presence') {
          return Reply(200, {
            'ref': 'r',
            'mode': 'open',
            'display_name': 'Maya',
            'show_last_seen': (o.data as Map)['show'],
          });
        }
        return Reply(404, {'error': 'unexpected ${o.method} ${o.path}'});
      });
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
                showLastSeen: show,
              ),
            ),
            accountProvider.overrideWith(
              (ref) async => Account.fromJson({'coins': 0, 'tier': ''}),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ProfileScreen(),
          ),
        ),
      );
      await t.pump();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.byKey(const Key('tab_privacy')));
      await t.pumpAndSettle();
      return requests;
    }

    testWidgets(
      'turning it off tells the server, and the screen still answers',
      (t) async {
        final requests = await pumpProfile(t);
        final sw = find.byKey(const Key('show_last_seen'));
        await t.scrollUntilVisible(
          sw,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          t.widget<SwitchListTile>(sw).value,
          isTrue,
          reason: 'on by default',
        );
        await t.tap(sw);
        await t.pumpAndSettle();
        final put = requests
            .where((r) => r.method == 'PUT' && r.path == '/users/me/presence')
            .toList();
        expect(put, hasLength(1));
        expect((put.single.data as Map)['show'], false);
      },
    );

    testWidgets('a saved "off" shows as off', (t) async {
      await pumpProfile(t, show: false);
      final sw = find.byKey(const Key('show_last_seen'));
      await t.scrollUntilVisible(
        sw,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(t.widget<SwitchListTile>(sw).value, isFalse);
    });

    testWidgets('it says that hiding yours hides theirs', (t) async {
      await pumpProfile(t);
      final sw = find.byKey(const Key('show_last_seen'));
      await t.scrollUntilVisible(
        sw,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('you will not see'), findsOneWidget);
    });
  });
}
