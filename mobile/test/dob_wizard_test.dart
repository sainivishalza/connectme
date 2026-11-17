import 'package:connectme/core/network/token_store.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/core/validators.dart';
import 'package:connectme/features/auth/screens/register_screen.dart';
import 'package:connectme/features/auth/widgets/dob_wizard.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

// Midday UTC on 8 Nov 2026. The server counts age on the UTC-12 calendar, so
// someone born on 7 Nov 2008 is 18 here and someone born on 8 Nov 2008 is not.
final fixedNow = DateTime.utc(2026, 11, 8, 10);

class Opener {
  Opener(this.t);
  final WidgetTester t;
  DateTime? result;
  bool done = false;

  Future<void> open({double width = 390, double height = 844, double textScale = 1.0, bool dark = false}) async {
    t.view.physicalSize = Size(width, height);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
      home: Builder(
        builder: (c) => Scaffold(
          body: Center(
            child: TextButton(
              key: const Key('open'),
              onPressed: () async {
                result = await showDobWizard(c, now: fixedNow);
                done = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle();
  }

  Future<void> tapKey(String k) async {
    final f = find.byKey(Key(k));
    await t.scrollUntilVisible(f, 120, scrollable: find.descendant(of: find.byType(DobWizard), matching: find.byType(Scrollable)).first);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }
}

/// The button inside an option, whose key is on the option itself.
FilledButton button(WidgetTester t, String key) => t.widget<FilledButton>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(FilledButton)));

void main() {
  group('the rules for which dates can be chosen', () {
    test('days in a month, with leap years', () {
      expect(daysInMonth(2024, 2), 29);
      expect(daysInMonth(2023, 2), 28);
      expect(daysInMonth(2000, 2), 29, reason: 'divisible by 400');
      expect(daysInMonth(1900, 2), 28, reason: 'divisible by 100 but not 400');
      expect([for (var m = 1; m <= 12; m++) daysInMonth(2023, m)], [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]);
    });

    test('years run from the newest adult year back 100 years', () {
      final years = adultYears(fixedNow);
      expect(years.first, 2008);
      expect(years.last, 1926);
      expect(years.length, 83);
      expect(years, orderedEquals(List.of(years)..sort((a, b) => b.compareTo(a))));
    });

    test('in the newest year only the months and days that make someone 18 can be chosen', () {
      expect([for (var m = 1; m <= 12; m++) monthEnabled(2008, m, fixedNow)], [true, true, true, true, true, true, true, true, true, true, true, false]);
      expect(dayEnabled(2008, 11, 7, fixedNow), isTrue);
      expect(dayEnabled(2008, 11, 8, fixedNow), isFalse);
      expect(dayEnabled(2008, 11, 30, fixedNow), isFalse);
      expect([for (var m = 1; m <= 12; m++) monthEnabled(2007, m, fixedNow)], everyElement(isTrue));
    });

    test('no date the wizard allows is under 18, by the same rule the server uses', () {
      for (final y in adultYears(fixedNow)) {
        for (var m = 1; m <= 12; m++) {
          for (var d = 1; d <= daysInMonth(y, m); d++) {
            final ok = dayEnabled(y, m, d, fixedNow);
            expect(ok, Validators.isAdult(DateTime(y, m, d), fixedNow), reason: '$y-$m-$d');
          }
          // A month is offered exactly when its first day is allowed.
          expect(monthEnabled(y, m, fixedNow), dayEnabled(y, m, 1, fixedNow), reason: '$y-$m');
        }
      }
    });
  });

  group('choosing a date', () {
    testWidgets('year, then month, then day; each choice moves on and the date comes back', (t) async {
      final o = Opener(t);
      await o.open();
      expect(find.text('Your date of birth'), findsOneWidget);
      expect(find.text('What year were you born?'), findsOneWidget);
      await o.tapKey('dob_year_1994');
      expect(find.text('What month were you born?'), findsOneWidget);
      expect(find.byKey(const Key('dob_chip_year')), findsOneWidget);
      expect(find.text('Year: 1994'), findsOneWidget);
      await o.tapKey('dob_month_10');
      expect(find.text('What day were you born?'), findsOneWidget);
      expect(find.text('Month: Oct'), findsOneWidget);
      await o.tapKey('dob_day_15');
      expect(o.done, isTrue);
      expect(o.result, DateTime(1994, 10, 15));
      expect(find.byType(DobWizard), findsNothing);
    });

    testWidgets('tapping a chosen part goes back to it and forgets what came after', (t) async {
      final o = Opener(t);
      await o.open();
      await o.tapKey('dob_year_1994');
      await o.tapKey('dob_month_10');
      await t.tap(find.byKey(const Key('dob_chip_year')));
      await t.pumpAndSettle();
      expect(find.text('What year were you born?'), findsOneWidget);
      expect(find.byKey(const Key('dob_chip_year')), findsNothing);
      expect(find.byKey(const Key('dob_chip_month')), findsNothing);
      await o.tapKey('dob_year_1995');
      await o.tapKey('dob_month_2');
      await t.tap(find.byKey(const Key('dob_chip_month')));
      await t.pumpAndSettle();
      expect(find.text('What month were you born?'), findsOneWidget);
      expect(find.text('Year: 1995'), findsOneWidget, reason: 'going back one step keeps the earlier choices');
    });

    testWidgets('the back button goes up a step, and closes from the first one with nothing chosen', (t) async {
      final o = Opener(t);
      await o.open();
      await o.tapKey('dob_year_1994');
      await o.tapKey('dob_month_10');
      await t.tap(find.byKey(const Key('dob_back')));
      await t.pumpAndSettle();
      expect(find.text('What month were you born?'), findsOneWidget);
      await t.tap(find.byKey(const Key('dob_back')));
      await t.pumpAndSettle();
      expect(find.text('What year were you born?'), findsOneWidget);
      await t.tap(find.byKey(const Key('dob_back')));
      await t.pumpAndSettle();
      expect(find.byType(DobWizard), findsNothing);
      expect(o.done, isTrue);
      expect(o.result, isNull);
    });

    testWidgets('closing the sheet chooses nothing', (t) async {
      final o = Opener(t);
      await o.open();
      await o.tapKey('dob_year_1994');
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      expect(o.result, isNull);
    });

    testWidgets('February has 29 days only in a leap year', (t) async {
      final leap = Opener(t);
      await leap.open();
      await leap.tapKey('dob_year_2000');
      await leap.tapKey('dob_month_2');
      expect(find.byKey(const Key('dob_day_29')), findsOneWidget);
      expect(find.byKey(const Key('dob_day_30')), findsNothing);
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      final plain = Opener(t);
      await plain.open();
      await plain.tapKey('dob_year_2001');
      await plain.tapKey('dob_month_2');
      expect(find.byKey(const Key('dob_day_28')), findsOneWidget);
      expect(find.byKey(const Key('dob_day_29')), findsNothing);
    });

    testWidgets('someone who turns 18 later this year cannot choose a month or day that makes them 17', (t) async {
      final o = Opener(t);
      await o.open();
      await o.tapKey('dob_year_2008');
      // December 2008 is not available, November is.
      final dec = button(t, 'dob_month_12');
      expect(dec.onPressed, isNull);
      await t.tap(find.byKey(const Key('dob_month_12')), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.text('What month were you born?'), findsOneWidget, reason: 'tapping an unavailable month does nothing');
      await o.tapKey('dob_month_11');
      expect(button(t, 'dob_day_7').onPressed, isNotNull);
      expect(button(t, 'dob_day_8').onPressed, isNull);
      await t.tap(find.byKey(const Key('dob_day_8')), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(o.done, isFalse);
      await o.tapKey('dob_day_7');
      expect(o.result, DateTime(2008, 11, 7));
    });

    testWidgets('no year newer than the first adult year is offered', (t) async {
      final o = Opener(t);
      await o.open();
      expect(find.byKey(const Key('dob_year_2008')), findsOneWidget);
      expect(find.byKey(const Key('dob_year_2009')), findsNothing);
      expect(find.byKey(const Key('dob_year_2026')), findsNothing);
    });

    testWidgets('months are named in the language of the phone, three letters each', (t) async {
      final o = Opener(t);
      await o.open();
      await o.tapKey('dob_year_1994');
      for (final m in ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']) {
        expect(find.descendant(of: find.byType(DobWizard), matching: find.text(m)), findsOneWidget, reason: m);
      }
    });
  });

  group('layout', () {
    for (final (w, h) in [(320.0, 568.0), (360.0, 640.0), (430.0, 932.0)]) {
      for (final scale in [1.0, 1.5, 2.4]) {
        for (final dark in [false, true]) {
          testWidgets('no overflow at $w px, ${scale}x text, ${dark ? 'dark' : 'light'}, through all three steps', (t) async {
            final o = Opener(t);
            await o.open(width: w, height: h, textScale: scale, dark: dark);
            expect(t.takeException(), isNull);
            await o.tapKey('dob_year_1994');
            expect(t.takeException(), isNull);
            await o.tapKey('dob_month_10');
            expect(t.takeException(), isNull);
            await t.scrollUntilVisible(find.byKey(const Key('dob_day_31')), 120, scrollable: find.descendant(of: find.byType(DobWizard), matching: find.byType(Scrollable)).first);
            expect(find.byKey(const Key('dob_day_31')), findsOneWidget);
            expect(t.takeException(), isNull);
          });
        }
      }
    }

    testWidgets('every option is at least 48 px tall', (t) async {
      final o = Opener(t);
      await o.open();
      for (final k in ['dob_year_2008', 'dob_year_1994']) {
        expect(t.getSize(find.byKey(Key(k))).height, greaterThanOrEqualTo(48), reason: k);
      }
      expect(t.getSize(find.byKey(const Key('dob_back'))).width, greaterThanOrEqualTo(48));
    });
  });

  group('on the sign-up screen', () {
    testWidgets('the field opens the wizard, shows the chosen date, and sends it in the ISO form the server expects', (t) async {
      t.view.physicalSize = const Size(800, 2000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      Map? sent;
      final client = fakeClient((o) async {
        if (o.path == '/auth/register') {
          sent = o.data as Map;
          return Reply(204);
        }
        return Reply(404);
      });
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => const RegisterScreen()),
        GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('LOGIN'))),
        GoRoute(path: '/verify', builder: (_, _) => const Scaffold(body: Text('VERIFY'))),
      ]);
      await t.pumpWidget(ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(client), tokenStoreProvider.overrideWithValue(MemoryTokenStore())],
        child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
      ));
      await t.pump(const Duration(seconds: 1));
      await t.enterText(find.byKey(const Key('email')), 'ana@example.com');
      await t.enterText(find.byKey(const Key('password')), 'Correct-Horse-9-Battery');
      await t.ensureVisible(find.byKey(const Key('dob')));
      await t.tap(find.byKey(const Key('dob')));
      await t.pumpAndSettle();
      expect(find.byType(DobWizard), findsOneWidget);
      for (final k in ['dob_year_1994', 'dob_month_10', 'dob_day_15']) {
        await t.tap(find.byKey(Key(k)));
        await t.pumpAndSettle();
      }
      expect(find.byType(DobWizard), findsNothing);
      expect(find.text('Select'), findsNothing);
      expect(find.textContaining('1994'), findsOneWidget, reason: 'the field shows the date that was chosen');
      await t.ensureVisible(find.byKey(const Key('register')));
      await t.tap(find.byKey(const Key('register')));
      await t.pumpAndSettle();
      expect(sent, containsPair('date_of_birth', '1994-10-15'));
      expect(find.text('VERIFY'), findsOneWidget);
    });

    testWidgets('without a date the form still says the member must be 18', (t) async {
      t.view.physicalSize = const Size(800, 2000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var registered = false;
      final client = fakeClient((o) async {
        if (o.path == '/auth/register') registered = true;
        return Reply(204);
      });
      final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const RegisterScreen())]);
      await t.pumpWidget(ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(client), tokenStoreProvider.overrideWithValue(MemoryTokenStore())],
        child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
      ));
      await t.pump(const Duration(seconds: 1));
      await t.enterText(find.byKey(const Key('email')), 'ana@example.com');
      await t.enterText(find.byKey(const Key('password')), 'Correct-Horse-9-Battery');
      await t.ensureVisible(find.byKey(const Key('register')));
      await t.tap(find.byKey(const Key('register')));
      await t.pump();
      expect(find.text('You must be 18 or older'), findsOneWidget);
      expect(registered, isFalse);
    });
  });
}

