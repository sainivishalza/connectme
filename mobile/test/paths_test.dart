import 'package:connectme/core/features.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/settings/display_settings.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/paths/paths_repository.dart';
import 'package:connectme/features/paths/screens/paths_screen.dart';
import 'package:dio/dio.dart' show RequestOptions;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'appearance_test.dart' show MemoryDisplayStore;
import 'helpers.dart';

Map<String, dynamic> _person(String name, String when, {bool anonymous = false}) => {
      'ref': 'ref-$name',
      'anonymous': anonymous,
      'mode': anonymous ? 'incognito' : 'open',
      'display_name': anonymous ? '' : name,
      'age': 29,
      'tags': <String>[],
      'when': when,
    };

void main() {
  group('what the server says', () {
    test('a crossing is a person and how long ago, in steps', () {
      final v = PathsView.fromJson({
        'enabled': true,
        'results': [_person('Maya', 'hours'), _person('Noor', 'day'), _person('Ola', 'days')],
      });
      expect(v.enabled, isTrue);
      expect(v.crossings.map((c) => c.profile.title), ['Maya', 'Noor', 'Ola']);
      expect(v.crossings.map((c) => c.whenText), ['A few hours ago', 'Within the last day', 'A day or two ago']);
    });

    test('a step the app does not know says nothing, and an anonymous card is never kept', () {
      final v = PathsView.fromJson({
        'enabled': true,
        'results': [_person('Maya', 'last tuesday'), _person('x', 'hours', anonymous: true)],
      });
      expect(v.crossings, hasLength(1), reason: 'the server never sends an anonymous card, and the app would not show one');
      expect(v.crossings.single.whenText, '');
    });

    test('a missing list is an empty one, and off by default', () {
      final v = PathsView.fromJson({});
      expect(v.enabled, isFalse);
      expect(v.crossings, isEmpty);
    });
  });

  group('the screen', () {
    Future<List<RequestOptions>> pump(WidgetTester t, {required bool enabled, List<Map<String, dynamic>> results = const [], int failures = 0}) async {
      t.view.physicalSize = const Size(800, 2200);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final requests = <RequestOptions>[];
      var on = enabled;
      var failsLeft = failures;
      final client = fakeClient((o) async {
        requests.add(o);
        if (o.method == 'PUT' && o.path == '/paths/me') {
          on = (o.data as Map)['enabled'] as bool;
          return Reply(200, {'enabled': on});
        }
        if (o.method == 'GET' && o.path == '/paths') {
          if (failsLeft > 0) {
            failsLeft--;
            return Reply(500, {'error': 'boom'});
          }
          return Reply(200, {'enabled': on, 'results': on ? results : <Object>[]});
        }
        return Reply(404, {'error': 'unexpected ${o.method} ${o.path}'});
      });
      await t.pumpWidget(ProviderScope(
        retry: (_, _) => null,
        overrides: [apiClientProvider.overrideWithValue(client)],
        child: MaterialApp(theme: AppTheme.light(), home: const PathsScreen()),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      return requests;
    }

    testWidgets('lists who you crossed paths with and how long ago', (t) async {
      await pump(t, enabled: true, results: [_person('Maya', 'hours'), _person('Noor', 'days')]);
      expect(find.text('Maya'), findsOneWidget);
      expect(find.text('Noor'), findsOneWidget);
      expect(find.text('A few hours ago'), findsOneWidget);
      expect(find.text('A day or two ago'), findsOneWidget);
    });

    testWidgets('says plainly when nobody has crossed your path', (t) async {
      await pump(t, enabled: true);
      expect(find.text('No crossed paths yet'), findsOneWidget);
    });

    testWidgets('when it is off, it says exactly what it keeps and offers to turn it on', (t) async {
      final requests = await pump(t, enabled: false, results: [_person('Maya', 'hours')]);
      final text = find.byKey(const Key('paths_explanation'));
      expect(text, findsOneWidget);
      final said = (t.widget<Text>(text).data ?? '').toLowerCase();
      for (final must in ['app is open', 'deleted after 48 hours', 'both', 'background', 'exact position']) {
        expect(said, contains(must), reason: 'the explanation has to say $must');
      }
      expect(find.text('Maya'), findsNothing);
      await t.tap(find.byKey(const Key('turn_on_paths')));
      await t.pumpAndSettle();
      final put = requests.where((r) => r.method == 'PUT' && r.path == '/paths/me').toList();
      expect(put, hasLength(1));
      expect((put.single.data as Map)['enabled'], true);
      expect(find.text('Maya'), findsOneWidget, reason: 'the list is fetched again once it is on');
    });

    testWidgets('the switch turns it off again, and says that this deletes what is kept', (t) async {
      final requests = await pump(t, enabled: true, results: [_person('Maya', 'hours')]);
      final sw = find.byKey(const Key('paths_switch'));
      expect(t.widget<SwitchListTile>(sw).value, isTrue);
      expect(find.textContaining('deleted'), findsOneWidget);
      await t.tap(sw);
      await t.pumpAndSettle();
      final put = requests.where((r) => r.method == 'PUT' && r.path == '/paths/me').toList();
      expect(put, hasLength(1));
      expect((put.single.data as Map)['enabled'], false);
      expect(find.text('Maya'), findsNothing);
    });

    testWidgets('a failed load says so and can be retried', (t) async {
      await pump(t, enabled: true, results: [_person('Maya', 'hours')], failures: 1);
      expect(find.text('Could not load'), findsOneWidget);
      await t.tap(find.byType(OutlinedButton));
      await t.pumpAndSettle();
      expect(find.text('Maya'), findsOneWidget);
    });
  });

  group('the way in, on Nearby', () {
    Future<void> pumpNearby(WidgetTester t, {required bool allowed, List<String>? went}) async {
      t.view.physicalSize = const Size(800, 2200);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final client = fakeClient((o) async {
        if (o.path == '/users/nearby') return Reply(200, {'results': <Object>[]});
        return Reply(404, {'error': 'unexpected ${o.method} ${o.path}'});
      });
      await t.pumpWidget(ProviderScope(
        retry: (_, _) => null,
        overrides: [
          apiClientProvider.overrideWithValue(client),
          displayStoreProvider.overrideWithValue(MemoryDisplayStore()),
          featuresProvider.overrideWith((ref) async => Features({'paths': allowed})),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const Scaffold(body: NearbyList())),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    testWidgets('a Crossed paths chip is there when the server has the feature on', (t) async {
      await pumpNearby(t, allowed: true);
      expect(find.byKey(const Key('paths_entry')), findsOneWidget);
    });

    testWidgets('and is not there when it is off', (t) async {
      await pumpNearby(t, allowed: false);
      expect(find.byKey(const Key('paths_entry')), findsNothing);
    });
  });
}
