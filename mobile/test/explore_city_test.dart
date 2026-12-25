import 'package:connectme/core/providers.dart';
import 'package:connectme/core/settings/display_settings.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/discovery/widgets/filter_sheet.dart';
import 'package:dio/dio.dart' show RequestOptions;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'appearance_test.dart' show MemoryDisplayStore;
import 'helpers.dart';

Map<String, dynamic> _person(String name) => {
  'ref': 'ref-$name',
  'anonymous': false,
  'mode': 'open',
  'display_name': name,
  'age': 28,
  'tags': <String>[],
  'distance': 'within 2 km',
};

void main() {
  group('the filter', () {
    test('no city by default, and it is sent only when one is chosen', () {
      expect(const NearbyFilter().city, isNull);
      expect(const NearbyFilter().toQuery().containsKey('city'), isFalse);
      final f = const NearbyFilter().copyWith(
        city: 'bangkok',
        cityName: 'Bangkok',
      );
      expect(f.toQuery()['city'], 'bangkok');
      expect(f.cityName, 'Bangkok');
    });

    test('a city counts as one filter on, and can be cleared without touching the rest', () {
      final f = const NearbyFilter(
        radiusKm: 10,
        goal: 'dating',
      ).copyWith(city: 'phuket', cityName: 'Phuket');
      expect(
        f.activeCount,
        const NearbyFilter(radiusKm: 10, goal: 'dating').activeCount + 1,
      );
      final back = f.copyWith(clearCity: true);
      expect(back.city, isNull);
      expect(back.cityName, isNull);
      expect(back.radiusKm, 10);
      expect(back.goal, 'dating');
    });
  });

  group('on the Nearby tab', () {
    Future<List<RequestOptions>> pump(
      WidgetTester t, {
      bool citiesFail = false,
    }) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final requests = <RequestOptions>[];
      var citiesFailsLeft = citiesFail ? 1 : 0;
      final client = fakeClient((o) async {
        requests.add(o);
        if (o.path == '/users/nearby') {
          final city = o.queryParameters['city'];
          return Reply(200, {
            'results': [_person(city == 'bangkok' ? 'Somchai' : 'Local')],
          });
        }
        if (o.path == '/users/cities') {
          if (citiesFailsLeft > 0) {
            citiesFailsLeft--;
            return Reply(500, {'error': 'boom'});
          }
          return Reply(200, {
            'cities': [
              {'key': 'bangkok', 'name': 'Bangkok'},
              {'key': 'chiang-mai', 'name': 'Chiang Mai'},
            ],
          });
        }
        return Reply(404, {'error': 'unexpected ${o.method} ${o.path}'});
      });
      await t.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            apiClientProvider.overrideWithValue(client),
            displayStoreProvider.overrideWithValue(MemoryDisplayStore()),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: NearbyList()),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      return requests;
    }

    testWidgets(
      'offers to explore a city, and shows where you really are until you do',
      (t) async {
        await pump(t);
        expect(find.byKey(const Key('explore_city')), findsOneWidget);
        expect(find.byKey(const Key('explore_banner')), findsNothing);
        expect(find.text('Local'), findsOneWidget);
      },
    );

    testWidgets(
      'choosing a city searches there, says so plainly, and stopping goes back',
      (t) async {
        final requests = await pump(t);
        await t.tap(find.byKey(const Key('explore_city')));
        await t.pumpAndSettle();
        expect(find.text('Bangkok'), findsOneWidget);
        expect(find.text('Chiang Mai'), findsOneWidget);
        await t.tap(find.text('Bangkok'));
        await t.pumpAndSettle();

        final nearby = requests
            .where((r) => r.path == '/users/nearby')
            .toList();
        expect(nearby.last.queryParameters['city'], 'bangkok');
        expect(find.byKey(const Key('explore_banner')), findsOneWidget);
        expect(find.textContaining('Exploring Bangkok'), findsOneWidget);
        expect(
          find.textContaining('see you'),
          findsOneWidget,
          reason: 'it has to say that nobody there can see you',
        );
        expect(find.text('Somchai'), findsOneWidget);
        expect(find.text('Local'), findsNothing);

        await t.tap(find.byKey(const Key('stop_exploring')));
        await t.pumpAndSettle();
        expect(
          requests
              .where((r) => r.path == '/users/nearby')
              .last
              .queryParameters
              .containsKey('city'),
          isFalse,
        );
        expect(find.byKey(const Key('explore_banner')), findsNothing);
        expect(find.text('Local'), findsOneWidget);
      },
    );

    testWidgets('if the cities cannot be loaded it says so and can try again', (
      t,
    ) async {
      await pump(t, citiesFail: true);
      await t.tap(find.byKey(const Key('explore_city')));
      await t.pumpAndSettle();
      expect(find.text('Could not load'), findsOneWidget);
      await t.tap(find.byType(OutlinedButton));
      await t.pumpAndSettle();
      expect(find.text('Bangkok'), findsOneWidget);
    });
  });

  testWidgets(
    'Reset all in the filters leaves the city you are exploring alone',
    (t) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final c = ProviderContainer(
        overrides: [
          // The sheet reads the member's own interests.
          apiClientProvider.overrideWithValue(fakeClient((o) async => Reply(404))),
          nearbyFilterProvider.overrideWith(
            () => _Start(
              const NearbyFilter(
                radiusKm: 5,
                city: 'bangkok',
                cityName: 'Bangkok',
              ),
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: FilterSheet()),
          ),
        ),
      );
      await t.pump();
      await t.tap(find.byKey(const Key('radius_10'))); // not the default, so Reset all is on
      await t.pump();
      await t.tap(find.byKey(const Key('reset_filters')));
      await t.pump();
      await t.tap(find.byKey(const Key('apply_filters')));
      await t.pump();
      final f = c.read(nearbyFilterProvider);
      expect(
        f.city,
        'bangkok',
        reason: 'resetting the filters must not stop the exploring',
      );
      expect(f.cityName, 'Bangkok');
      expect(f.radiusKm, 25, reason: 'the radius goes back to the default');
      await t.pump(const Duration(seconds: 1)); // let the profile request finish
    },
  );
}

class _Start extends NearbyFilterNotifier {
  _Start(this.start);
  final NearbyFilter start;
  @override
  NearbyFilter build() => start;
}
