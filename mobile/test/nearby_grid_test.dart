import 'package:connectme/core/models.dart';
import 'package:connectme/shared/widgets/avatar.dart';
import 'package:connectme/core/settings/display_settings.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/density.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/discovery/widgets/profile_card.dart';
import 'package:connectme/features/discovery/widgets/profile_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'swipe_deck_test.dart' show person, png;

class MemStore implements DisplayStore {
  MemStore([this.saved = const DisplayPrefs()]);
  DisplayPrefs saved;
  int writes = 0;
  @override
  Future<DisplayPrefs> read() async => saved;
  @override
  Future<void> write(DisplayPrefs p) async {
    saved = p;
    writes++;
  }
}

PublicProfile open(String ref, String name, {bool verified = false}) =>
    PublicProfile.fromJson(
      person(ref, name, photos: ['/media/photos/$ref'], verified: verified),
    );

PublicProfile anonymous(String ref) => PublicProfile.fromJson({
  'ref': ref,
  'mode': 'incognito',
  'anonymous': true,
  'photos': <String>[],
  'tags': ['jazz', 'chess'],
  'distance': 'within 5 km',
});

Future<List<String>> pump(
  WidgetTester t,
  List<PublicProfile> people, {
  MemStore? store,
  double width = 390,
  double textScale = 1.0,
  ThemeData? theme,
}) async {
  t.view.physicalSize = Size(width, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final fetched = <String>[];
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        displayStoreProvider.overrideWithValue(store ?? MemStore()),
        nearbyProvider.overrideWith((ref) async => people),
        photoBytesProvider.overrideWith((ref, path) async {
          fetched.add(path);
          return png;
        }),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: NearbyList()),
      ),
    ),
  );
  await t.pumpAndSettle();
  return fetched;
}

void main() {
  final four = [
    open('a', 'Ana'),
    open('b', 'Bea', verified: true),
    open('c', 'Cleo'),
    open('d', 'Dara'),
  ];

  group('how many columns are used', () {
    test('what was chosen, unless the text is too large for it', () {
      expect(columnsFor(chosen: 3, width: 390, textScale: 1.0), 3);
      expect(columnsFor(chosen: 2, width: 390, textScale: 1.0), 2);
      expect(columnsFor(chosen: 1, width: 390, textScale: 1.0), 1);
      expect(
        columnsFor(chosen: 3, width: 390, textScale: 1.3),
        2,
        reason: 'a third column is too narrow for large text',
      );
      expect(columnsFor(chosen: 2, width: 390, textScale: 1.3), 2);
      expect(columnsFor(chosen: 3, width: 390, textScale: 1.8), 1);
      expect(columnsFor(chosen: 2, width: 390, textScale: 2.4), 1);
    });
    test('wide screens (web, tablets) get more columns so tiles do not become huge', () {
      expect(columnsFor(chosen: 2, width: 700, textScale: 1.0), 3);
      expect(columnsFor(chosen: 2, width: 1200, textScale: 1.0), 4);
      expect(
        columnsFor(chosen: 1, width: 1200, textScale: 1.0),
        1,
        reason: 'the one-column view is the big card',
      );
    });
  });

  testWidgets('two columns of photo tiles are the default', (t) async {
    await pump(t, four);
    expect(find.byType(ProfileTile), findsNWidgets(4));
    expect(find.byType(ProfileCard), findsNothing);
    final a = t.getTopLeft(find.byType(ProfileTile).at(0)),
        b = t.getTopLeft(find.byType(ProfileTile).at(1));
    final c = t.getTopLeft(find.byType(ProfileTile).at(2));
    expect(b.dy, a.dy, reason: 'the second tile sits beside the first');
    expect(c.dy, greaterThan(a.dy), reason: 'the third starts a new row');
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('within 2 km'), findsNWidgets(4));
  });

  testWidgets('a tile is 4:5 with the photo behind the text', (t) async {
    await pump(t, four);
    final s = t.getSize(find.byType(ProfileTile).first);
    expect(s.width / s.height, closeTo(4 / 5, 0.01));
  });

  testWidgets(
    'one column is the existing big card, three columns are tighter tiles',
    (t) async {
      await pump(t, four);
      await t.tap(find.byTooltip('One column'));
      await t.pumpAndSettle();
      expect(find.byType(ProfileCard), findsWidgets);
      expect(find.byType(ProfileTile), findsNothing);

      await t.tap(find.byTooltip('Three columns'));
      await t.pumpAndSettle();
      expect(find.byType(ProfileCard), findsNothing);
      final tops = [
        for (var i = 0; i < 3; i++)
          t.getTopLeft(find.byType(ProfileTile).at(i)).dy,
      ];
      expect(tops.toSet().length, 1, reason: 'three tiles share the first row');
      expect(
        t.getTopLeft(find.byType(ProfileTile).at(3)).dy,
        greaterThan(tops.first),
      );
    },
  );

  testWidgets('the choice is saved and the next start uses it', (t) async {
    final store = MemStore();
    await pump(t, four, store: store);
    await t.tap(find.byTooltip('Three columns'));
    await t.pumpAndSettle();
    expect(store.saved.browseColumns, 3);

    await t.pumpWidget(const SizedBox());
    await pump(t, four, store: MemStore(store.saved));
    await t.pumpAndSettle();
    final tops = [
      for (var i = 0; i < 3; i++)
        t.getTopLeft(find.byType(ProfileTile).at(i)).dy,
    ];
    expect(tops.toSet().length, 1, reason: 'three columns after a restart');
  });

  testWidgets('a stored value that is not 1, 2 or 3 is ignored', (t) async {
    await pump(t, four, store: MemStore(const DisplayPrefs(browseColumns: 7)));
    expect(find.byType(ProfileTile), findsNWidgets(4));
    final a = t.getTopLeft(find.byType(ProfileTile).at(0)),
        b = t.getTopLeft(find.byType(ProfileTile).at(1));
    final c = t.getTopLeft(find.byType(ProfileTile).at(2));
    expect(b.dy, a.dy);
    expect(c.dy, greaterThan(a.dy), reason: 'falls back to two columns');
  });

  testWidgets('large text moves to fewer columns instead of overflowing', (
    t,
  ) async {
    await pump(
      t,
      four,
      store: MemStore(const DisplayPrefs(browseColumns: 3)),
      textScale: 2.0,
    );
    expect(
      find.byType(ProfileCard),
      findsWidgets,
      reason: 'at 2x text the one-column card is used',
    );
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'an anonymous member is a veiled tile: no name, no photo request',
    (t) async {
      final fetched = await pump(t, [anonymous('x'), open('a', 'Ana')]);
      final anon = find.widgetWithText(ProfileTile, 'Anonymous');
      expect(anon, findsOneWidget);
      expect(
        find.descendant(of: anon, matching: find.byType(Image)),
        findsNothing,
      );
      expect(fetched, [
        '/media/photos/a',
      ], reason: 'only the Open member\'s photo is fetched');
      expect(
        find.descendant(of: anon, matching: find.text('Incognito')),
        findsOneWidget,
        reason: 'the mode is shown, in sentence case',
      );
    },
  );

  testWidgets('every tile has one spoken description with name and distance', (
    t,
  ) async {
    await pump(t, [anonymous('x'), open('b', 'Bea', verified: true)]);
    final handle = t.ensureSemantics();
    expect(
      find.bySemanticsLabel(RegExp(r'^Bea, verified, within 2 km')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^Anonymous, Incognito, within 5 km')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('tapping a tile opens the profile', (t) async {
    await pump(t, four);
    await t.tap(find.byType(ProfileTile).at(1));
    await t.pumpAndSettle();
    expect(
      find.text('hello from Bea'),
      findsOneWidget,
      reason: 'the profile sheet shows the intro',
    );
  });

  for (final width in [320.0, 360.0, 430.0]) {
    for (final cols in [1, 2, 3]) {
      testWidgets(
        'no overflow at $width px wide, $cols columns, long names, dark theme',
        (t) async {
          final long = [
            open(
              'a',
              'A very very long display name that must not run off the tile',
              verified: true,
            ),
            anonymous('x'),
            open('c', 'Cleo'),
          ];
          await pump(
            t,
            long,
            store: MemStore(DisplayPrefs(browseColumns: cols)),
            width: width,
            theme: AppTheme.dark(),
          );
          expect(t.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('empty and loading states still work with the switch present', (
    t,
  ) async {
    await pump(t, const []);
    expect(find.text('No one nearby'), findsOneWidget);
    expect(find.byType(ProfileTile), findsNothing);
  });
}
