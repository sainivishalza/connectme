import 'package:connectme/core/models.dart';
import 'package:dio/dio.dart' show RequestOptions;
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/widgets/profile_card.dart';
import 'package:connectme/features/payments/payments_repository.dart';
import 'package:connectme/features/profile/profile_repository.dart';
import 'package:connectme/features/profile/screens/profile_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

PublicProfile _person({String joined = '', bool anonymous = false}) =>
    PublicProfile.fromJson({
      'ref': 'r1',
      'anonymous': anonymous,
      'mode': anonymous ? 'incognito' : 'open',
      'display_name': anonymous ? '' : 'Maya',
      'age': 29,
      'distance': 'within 2 km',
      'tags': <String>[],
      if (joined.isNotEmpty) 'joined': joined,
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
    test('a card carries the month the person joined, or nothing', () {
      expect(_person(joined: '2025-03').joined, '2025-03');
      expect(_person().joined, '');
    });

    test(
      'it is said as a month and a year, and never for an anonymous card',
      () {
        expect(
          _person(joined: '2025-03').joinedText,
          'Member since March 2025',
        );
        expect(
          _person(joined: '2026-11').joinedText,
          'Member since November 2026',
        );
        expect(_person().joinedText, '');
        expect(
          _person(joined: 'garbage').joinedText,
          '',
          reason: 'a value the app cannot read says nothing',
        );
        expect(
          _person(joined: '2025-03-17').joinedText,
          '',
          reason: 'a full date is not a month, and the app never shows a day',
        );
        expect(_person(joined: 'x2025-03').joinedText, '');
        expect(
          _person(joined: '2025-13').joinedText,
          '',
          reason: 'there is no month 13',
        );
        expect(
          _person(joined: '2025-03', anonymous: true).joinedText,
          '',
          reason: 'the app would not show it on an anonymous card even if sent',
        );
      },
    );

    test('your own choice defaults to showing, and follows the server', () {
      expect(
        OwnProfile.fromJson({'ref': 'r', 'mode': 'open'}).showJoined,
        isTrue,
      );
      expect(
        OwnProfile.fromJson({'ref': 'r', 'mode': 'open', 'show_joined': false})
            .showJoined,
        isFalse,
      );
    });
  });

  group('on a card', () {
    testWidgets('the full profile shows it', (t) async {
      await _pump(t, ProfileCard(profile: _person(joined: '2025-03')));
      expect(find.text('Member since March 2025'), findsOneWidget);
    });

    testWidgets('the full profile says nothing when the server did not', (
      t,
    ) async {
      await _pump(t, ProfileCard(profile: _person()));
      expect(find.textContaining('Member since'), findsNothing);
    });

    testWidgets('an anonymous card never shows it', (t) async {
      await _pump(
        t,
        ProfileCard(profile: _person(joined: '2025-03', anonymous: true)),
      );
      expect(find.textContaining('Member since'), findsNothing);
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
        if (o.method == 'PUT' && o.path == '/users/me/joined') {
          return Reply(200, {
            'ref': 'r',
            'mode': 'open',
            'display_name': 'Maya',
            'show_joined': (o.data as Map)['show'],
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
                showJoined: show,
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
      final sw = find.byKey(const Key('show_joined'));
      await t.scrollUntilVisible(
        sw,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      return requests;
    }

    testWidgets('turning it off tells the server', (t) async {
      final requests = await pumpProfile(t);
      final sw = find.byKey(const Key('show_joined'));
      expect(
        t.widget<SwitchListTile>(sw).value,
        isTrue,
        reason: 'on by default',
      );
      await t.tap(sw);
      await t.pumpAndSettle();
      final put = requests
          .where((r) => r.method == 'PUT' && r.path == '/users/me/joined')
          .toList();
      expect(put, hasLength(1));
      expect((put.single.data as Map)['show'], false);
    });

    testWidgets('a saved "off" shows as off', (t) async {
      await pumpProfile(t, show: false);
      expect(
        t.widget<SwitchListTile>(find.byKey(const Key('show_joined'))).value,
        isFalse,
      );
    });
  });
}
