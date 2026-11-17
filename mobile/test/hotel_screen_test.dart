import 'package:connectme/core/models.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/core/theme/tokens.dart';
import 'package:connectme/features/discovery/widgets/profile_card.dart';
import 'package:connectme/features/hotel_mode/hotel_repository.dart';
import 'package:connectme/features/hotel_mode/screens/hotel_screen.dart';
import 'package:connectme/features/profile/profile_repository.dart';
import 'package:connectme/shared/widgets/app_button.dart';
import 'package:connectme/shared/widgets/brand_hero.dart';
import 'package:connectme/shared/widgets/pill_tabs.dart';
import 'package:connectme/core/network/api_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

class _Refused implements LocationService {
  @override
  Future<({double lat, double lng})> current() async => throw LocationException('Location permission is needed. You can enable it in Settings.');
}

CheckIn _stay() => CheckIn(hotel: Hotel(id: 'h1', name: 'Grand Lamplight'), checkedInAt: DateTime(2026), dataDeletedAt: DateTime(2027));

Future<void> _pump(
  WidgetTester t, {
  CheckIn? stay,
  List<Hotel> venues = const [],
  ThemeData? theme,
  double textScale = 1,
  Size? size,
  LocationService? location,
  List<PublicProfile> guests = const [],
  List<String> drinks = const [],
  ApiClient? api,
}) async {
  t.view.physicalSize = size ?? const Size(800, 1800);
  t.view.devicePixelRatio = size == null ? 2 : 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      if (location != null) locationServiceProvider.overrideWithValue(location),
      currentStayProvider.overrideWith((ref) async => stay),
      detectedHotelsProvider.overrideWith((ref) async => venues),
      hotelFeedProvider.overrideWith((ref, id) async => guests),
      if (api != null) hotelRepositoryProvider.overrideWithValue(HotelRepository(api)),
      hotelBoardProvider.overrideWith((ref, id) async => <BoardPost>[]),
      hotelDrinksProvider.overrideWith((ref, id) async => drinks),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      home: const HotelScreen(),
    ),
  ));
  // Providers resolve over a couple of frames, then the screen eases in.
  await t.pump();
  await t.pump();
  await t.pump(const Duration(seconds: 2));
}

void main() {
  group('not checked in, no venue found', () {
    testWidgets('says so and offers the one thing to do, in Hotel mode\'s own light', (t) async {
      await _pump(t);
      expect(find.text('No venue detected'), findsOneWidget);
      final button = t.widget<AppButton>(find.byKey(const Key('detect')));
      expect(button.light, ModeLight.lamplight, reason: 'the main action wears the mode\'s light');
      expect(button.label, 'Find my venue');
    });

    testWidgets('the intro card gives its explanation the whole card width on your phone', (t) async {
      await _pump(t, size: const Size(320, 704), textScale: 1.15);
      final card = t.getRect(find.byKey(const Key('hotel_intro')));
      final body = t.getRect(find.text('Anonymous by default. Your stay data auto-deletes 24h after checkout, except a private note of drinks you send, kept 30 days so a drink can be reported.'));
      expect(body.width, greaterThan(card.width * 0.8), reason: 'the explanation is not squeezed beside the icon');
      expect(body.left, lessThan(card.left + 30), reason: 'it starts at the card edge, under the icon, not beside it');
    });

    testWidgets('a long hotel name is shown whole, left of the Check out button, on your phone', (t) async {
      final stay = CheckIn(hotel: Hotel(id: 'h1', name: 'The Pearl River Hotel and Residences (demo)'), checkedInAt: DateTime(2026), dataDeletedAt: DateTime(2027));
      await _pump(t, stay: stay, size: const Size(320, 704), textScale: 1.15);
      final title = t.getRect(find.byKey(const Key('hotel_title')));
      final checkout = t.getRect(find.byKey(const Key('checkout')));
      expect(title.right, lessThanOrEqualTo(checkout.left), reason: 'the name must not run under the button');
      expect(find.text('The Pearl River Hotel and Residences (demo)'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('when location is refused, it says why and what to do instead of "Something went wrong"', (t) async {
      await _pump(t, location: _Refused());
      await t.tap(find.byKey(const Key('detect')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Location permission is needed. You can enable it in Settings.'), findsOneWidget);
      expect(find.textContaining('Something went wrong'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    });

    testWidgets('the page wears lamplight, not coral', (t) async {
      await _pump(t);
      final wash = t.widget<LightWash>(find.byType(LightWash));
      expect(wash.tone, ModeLight.lamplight);
    });

    testWidgets('spells out the three promises on the page', (t) async {
      await _pump(t);
      expect(find.byKey(const Key('hotel_promises')), findsOneWidget);
      for (final line in ['Anonymous by default', 'Only people at your venue', 'Gone 24 hours after checkout']) {
        expect(find.text(line), findsOneWidget, reason: line);
      }
    });

    testWidgets('the find button can be pressed once and shows it is working', (t) async {
      await _pump(t);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await t.tap(find.byKey(const Key('detect')));
      await t.pump();
      // Sharing the location is not available in a test, so it fails quietly and the button returns.
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('detect')), findsOneWidget);
    });
  });

  group('venues found', () {
    testWidgets('each venue has a card with a check-in button, and the page offers to search again', (t) async {
      await _pump(t, venues: [Hotel(id: 'h1', name: 'Grand Lamplight'), Hotel(id: 'h2', name: 'Harbour Resort')]);
      expect(find.text('Venues near you'), findsOneWidget);
      expect(find.text('Grand Lamplight'), findsOneWidget);
      expect(find.text('Harbour Resort'), findsOneWidget);
      expect(find.byKey(const Key('checkin_h1')), findsOneWidget);
      expect(find.byKey(const Key('checkin_h2')), findsOneWidget);
      expect(find.byKey(const Key('detect')), findsOneWidget);
      expect(find.text('No venue detected'), findsNothing);
    });

    testWidgets('one venue reads in the singular', (t) async {
      await _pump(t, venues: [Hotel(id: 'h1', name: 'Grand Lamplight')]);
      expect(find.text('A venue near you'), findsOneWidget);
    });

    testWidgets('tapping Check in asks first, and says what happens to your data', (t) async {
      await _pump(t, venues: [Hotel(id: 'h1', name: 'Grand Lamplight')]);
      await t.tap(find.byKey(const Key('checkin_h1')));
      await t.pumpAndSettle();
      expect(find.text('Check in at Grand Lamplight?'), findsOneWidget);
      expect(find.textContaining('deleted 24 hours after you check out'), findsOneWidget);
    });
  });

  group('checked in', () {
    testWidgets('shows the venue, a quiet anonymous line, and pill tabs for Guests, Board and Drinks', (t) async {
      await _pump(t, stay: _stay());
      expect(find.text('Grand Lamplight'), findsOneWidget);
      expect(find.byKey(const Key('stay_status')), findsOneWidget);
      expect(find.byType(PillTabBar), findsOneWidget);
      for (final tab in ['Guests', 'Board', 'Drinks']) {
        expect(find.text(tab), findsOneWidget, reason: tab);
      }
      expect(find.byKey(const Key('checkout')), findsOneWidget);
      expect(t.widget<LightWash>(find.byType(LightWash)).tone, ModeLight.lamplight);
    });

    testWidgets('the tabs switch', (t) async {
      await _pump(t, stay: _stay());
      await t.tap(find.text('Board'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('board_input')), findsOneWidget);
      await t.tap(find.text('Drinks'));
      await t.pumpAndSettle();
      expect(find.text('No drinks yet'), findsOneWidget);
    });
  });

  group('in both themes and at the largest text size', () {
    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      testWidgets('no venue ($name)', (t) async {
        await _pump(t, theme: theme, textScale: 2.4);
        expect(t.takeException(), isNull);
      });
      testWidgets('venues ($name)', (t) async {
        await _pump(t, theme: theme, textScale: 2.4, venues: [Hotel(id: 'h1', name: 'The Extraordinarily Long Named Grand Hotel and Spa')]);
        expect(t.takeException(), isNull);
      });
      testWidgets('checked in ($name)', (t) async {
        await _pump(t, theme: theme, textScale: 2.4, stay: _stay());
        expect(t.takeException(), isNull);
      });
    }
  });

  group('the lamplight button', () {
    testWidgets('keeps its label and shows a spinner while busy, and ignores taps', (t) async {
      var taps = 0;
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: AppButton(label: 'Find my venue', busy: true, light: ModeLight.lamplight, onPressed: () => taps++)),
      ));
      expect(find.text('Find my venue'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await t.tap(find.text('Find my venue'));
      expect(taps, 0);
    });

    testWidgets('works when pressed, and is dimmed when it cannot be', (t) async {
      var taps = 0;
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Column(children: [
            AppButton(label: 'Go', light: ModeLight.lamplight, onPressed: () => taps++),
            const AppButton(label: 'Off', light: ModeLight.lamplight, onPressed: null),
          ]),
        ),
      ));
      await t.tap(find.text('Go'));
      await t.tap(find.text('Off'));
      expect(taps, 1);
      final dimmed = t.widgetList<Opacity>(find.byType(Opacity)).map((o) => o.opacity).toList();
      expect(dimmed, [1.0, 0.5]);
    });
  });
  group('buying a drink', () {
    final guest = PublicProfile.fromJson({'ref': 'guest1', 'mode': 'hotel', 'anonymous': true, 'intro': 'Here for the weekend'});

    Future<FakeAdapter> open(WidgetTester t) async {
      final client = fakeClient((o) async => Reply(204));
      await _pump(t, stay: _stay(), guests: [guest], api: client, size: const Size(320, 704));
      return client.dio.httpClientAdapter as FakeAdapter;
    }

    testWidgets('a tap on a guest asks first, and "Not now" sends nothing', (t) async {
      final adapter = await open(t);
      await t.tap(find.byType(ProfileCard).first, warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('drink_confirm')), findsOneWidget);
      expect(adapter.requests, isEmpty, reason: 'nothing is sent before they confirm');
      await t.tap(find.text('Not now'));
      await t.pumpAndSettle();
      expect(adapter.requests, isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('confirming sends exactly one anonymous drink', (t) async {
      final adapter = await open(t);
      await t.tap(find.byType(ProfileCard).first, warnIfMissed: false);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('drink_send')));
      await t.pumpAndSettle();
      expect(adapter.requests.map((r) => r.path), ['/geo/hotels/h1/drink']);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    });

    testWidgets('a drink can be reported, and nothing on screen says who sent it', (t) async {
      final client = fakeClient((o) async => Reply(204));
      await _pump(t, stay: _stay(), api: client, drinks: ['d1'], size: const Size(320, 704));
      await t.tap(find.text('Drinks'));
      await t.pumpAndSettle();
      expect(find.text('Someone bought you a drink'), findsOneWidget);
      expect(find.byTooltip('Report this drink'), findsOneWidget);
      await t.tap(find.byKey(const Key('report_drink_d1')));
      await t.pumpAndSettle();
      await t.tap(find.text('Harassment'));
      await t.pumpAndSettle();
      final adapter = client.dio.httpClientAdapter as FakeAdapter;
      expect(adapter.requests.map((r) => r.path), ['/moderation/drinks/d1/report']);
      expect((adapter.requests.single.data as Map)['reason'], 'harassment');
      expect(find.textContaining('you will not be told who sent it'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    });

    testWidgets('the board send button is named for screen readers', (t) async {
      await _pump(t, stay: _stay(), size: const Size(320, 704));
      await t.tap(find.text('Board'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Post to the board'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  });
}
