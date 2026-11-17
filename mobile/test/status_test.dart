import 'package:connectme/core/models.dart';
import 'package:connectme/core/network/token_store.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/widgets/deck_card.dart';
import 'package:connectme/features/payments/payments_repository.dart';
import 'package:connectme/features/profile/screens/profile_screen.dart';
import 'package:connectme/features/profile/widgets/status.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<String?> _openSheet(WidgetTester t, {String current = '', Future<void> Function()? act, double textScale = 1}) async {
  t.view.physicalSize = const Size(400, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  String? result = 'unset';
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
    home: Builder(
      builder: (c) => Scaffold(
        body: TextButton(onPressed: () async => result = await showStatusSheet(c, current: current), child: const Text('open')),
      ),
    ),
  ));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  if (act != null) {
    await act();
    await t.pumpAndSettle();
  }
  return result;
}

PublicProfile _person({String mood = '', bool anonymous = false}) => PublicProfile(ref: 'r', anonymous: anonymous, mode: 'open', displayName: 'Mina', age: 29, mood: mood);

void main() {
  group('the status sheet', () {
    testWidgets('a preset fills the field, and saving returns it', (t) async {
      final r = await _openSheet(t, act: () async {
        await t.tap(find.byKey(const Key('status_preset_1')));
        await t.pump();
        expect(t.widget<TextField>(find.byKey(const Key('status_field'))).controller!.text, kStatusPresets[1]);
        await t.tap(find.byKey(const Key('status_save')));
      });
      expect(r, kStatusPresets[1]);
    });

    testWidgets('your own words are trimmed', (t) async {
      final r = await _openSheet(t, act: () async {
        await t.enterText(find.byKey(const Key('status_field')), '  Hiking on Sunday  ');
        await t.tap(find.byKey(const Key('status_save')));
      });
      expect(r, 'Hiking on Sunday');
    });

    testWidgets('it starts with the current status', (t) async {
      await _openSheet(t, current: 'Out tonight');
      expect(t.widget<TextField>(find.byKey(const Key('status_field'))).controller!.text, 'Out tonight');
    });

    testWidgets('removing it returns an empty string', (t) async {
      final r = await _openSheet(t, current: 'Out tonight', act: () => t.tap(find.byKey(const Key('status_remove'))));
      expect(r, '');
    });

    testWidgets('there is nothing to remove when there is no status', (t) async {
      await _openSheet(t);
      expect(find.byKey(const Key('status_remove')), findsNothing);
    });

    testWidgets('closing without saving returns nothing, so the status is not changed', (t) async {
      final r = await _openSheet(t, current: 'Out tonight', act: () async {
        await t.tapAt(const Offset(200, 20));
      });
      expect(r, isNull);
    });

    testWidgets('the field stops at the server limit', (t) async {
      await _openSheet(t, act: () => t.enterText(find.byKey(const Key('status_field')), 'x' * 80));
      expect(t.widget<TextField>(find.byKey(const Key('status_field'))).controller!.text.length, kStatusMax);
    });

    testWidgets('fits on a short screen at the largest text size', (t) async {
      await _openSheet(t, current: 'Out tonight', textScale: 2.4);
      expect(t.takeException(), isNull);
    });
  });

  group('the pill', () {
    testWidgets('shows the text on a card and on a photo', (t) async {
      for (final dark in [false, true]) {
        await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: StatusPill(text: 'Out tonight', onDark: dark))));
        expect(find.text('Out tonight'), findsOneWidget);
        expect(find.byKey(const Key('status_pill')), findsOneWidget);
      }
    });

    testWidgets('a long status is cut with an ellipsis, not overflowed', (t) async {
      await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: SizedBox(width: 120, child: StatusPill(text: 'x' * 50)))));
      expect(t.takeException(), isNull);
    });

    testWidgets('a screen reader says "Status:" first', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: const Scaffold(body: StatusPill(text: 'Out tonight'))));
      expect(find.bySemanticsLabel('Status: Out tonight'), findsOneWidget);
      h.dispose();
    });
  });

  group('on the discover card', () {
    Future<void> card(WidgetTester t, PublicProfile p) async {
      await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: SizedBox(width: 360, height: 560, child: DeckCard(profile: p)))));
      await t.pump();
    }

    testWidgets('a status is shown under the name', (t) async {
      await card(t, _person(mood: 'Free this weekend'));
      expect(find.text('Free this weekend'), findsOneWidget);
    });

    testWidgets('no status, no pill', (t) async {
      await card(t, _person());
      expect(find.byKey(const Key('status_pill')), findsNothing);
    });

    test('a screen reader hears the status', () {
      expect(describeProfile(_person(mood: 'Out tonight')), contains('Status: Out tonight'));
      expect(describeProfile(_person()), isNot(contains('Status')));
    });
  });

  group('on your own profile', () {
    late List<Map<String, dynamic>> patches;
    String stored = '';

    Future<void> pumpProfile(WidgetTester t, {String status = ''}) async {
      stored = status;
      patches = [];
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final tokens = MemoryTokenStore();
      final client = fakeClient((o) async {
        if (o.path == '/users/me' && o.method == 'PATCH') {
          patches.add(Map<String, dynamic>.from(o.data as Map));
          stored = (o.data as Map)['mood'] as String;
        }
        if (o.path == '/users/me') {
          return Reply(200, {'ref': 'r', 'mode': 'open', 'display_name': 'Maya', 'age': 29, 'mood': stored, 'onboarded': true});
        }
        return Reply(404);
      }, tokens: tokens);
      await t.pumpWidget(ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(client),
          tokenStoreProvider.overrideWithValue(tokens),
          accountProvider.overrideWith((ref) async => Account.fromJson({'coins': 1, 'tier': ''})),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const ProfileScreen()),
      ));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
    }

    testWidgets('with no status it invites you to set one', (t) async {
      await pumpProfile(t);
      expect(find.text('Set a status'), findsOneWidget);
      expect(find.byKey(const Key('status_pill')), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2)); // let the page's timers run out
    });

    testWidgets('setting a status saves it and shows it at once', (t) async {
      await pumpProfile(t);
      await t.tap(find.byKey(const Key('status_chip')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('status_preset_0')));
      await t.pump();
      await t.tap(find.byKey(const Key('status_save')));
      await t.pumpAndSettle();
      expect(patches, [
        {'mood': kStatusPresets[0]}
      ]);
      expect(find.text(kStatusPresets[0]), findsOneWidget);
      expect(find.text('Set a status'), findsNothing);
    });

    testWidgets('removing it clears it', (t) async {
      await pumpProfile(t, status: 'Out tonight');
      expect(find.text('Out tonight'), findsOneWidget);
      await t.tap(find.byKey(const Key('status_chip')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('status_remove')));
      await t.pumpAndSettle();
      expect(patches, [
        {'mood': ''}
      ]);
      expect(find.text('Set a status'), findsOneWidget);
    });

    testWidgets('closing the sheet without saving changes nothing', (t) async {
      await pumpProfile(t, status: 'Out tonight');
      await t.tap(find.byKey(const Key('status_chip')));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(200, 20));
      await t.pumpAndSettle();
      expect(patches, isEmpty);
    });
  });
}
