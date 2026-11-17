import 'dart:async';

import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/profile/profile_repository.dart';
import 'package:connectme/features/profile/screens/edit_profile_screen.dart';
import 'package:connectme/features/safety/safety_screen.dart';
import 'package:connectme/shared/widgets/settings_kit.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

/// The owner's phone: 320 dp wide, text 1.15x.
const _phone = Size(320, 704);

Widget _app(Widget home, {ThemeData? theme, double scale = 1.15}) => MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
      home: home,
    );

Future<void> _show(WidgetTester t, Widget app, {Size size = _phone}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(app);
  await t.pump(const Duration(seconds: 1));
}

Future<void> _reach(WidgetTester t, String key) async {
  await t.scrollUntilVisible(find.byKey(Key(key)), 150, scrollable: find.byType(Scrollable).first);
  expect(find.byKey(Key(key)), findsOneWidget, reason: key);
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2)); // let the page's timers run out
}

Handler _safetyApi({bool contacts = true, bool plans = true}) => (o) async {
      if (o.path == '/safety/contacts' && o.method == 'GET') {
        return Reply(200, {
          'contacts': contacts
              ? [
                  {'id': 'c1', 'name': 'Aunt Rosa with a rather long name', 'email': 'rosa.with.a.very.long.address@example.org', 'confirmed': true},
                  {'id': 'c2', 'name': 'Brother', 'email': 'bro@example.org', 'confirmed': false},
                ]
              : <Map<String, dynamic>>[],
        });
      }
      if (o.path == '/safety/plans' && o.method == 'GET') {
        return Reply(200, {
          'plans': plans
              ? [
                  {
                    'id': 'p1', 'contact': 'Aunt Rosa', 'place': 'Cafe Luna', 'status': 'active', 'can_extend': true, 'who': 'Mina',
                    'meet_at': DateTime.now().toUtc().toIso8601String(), 'checkin_by': DateTime.now().toUtc().toIso8601String(),
                  }
                ]
              : <Map<String, dynamic>>[],
        });
      }
      return Reply(404);
    };

OwnProfile _me() => OwnProfile(ref: 'r', mode: 'open', displayName: 'Maya', age: 29, bio: 'Coffee and walks', intro: 'Hello', tags: ['coffee', 'film'], gender: 'woman');

void main() {
  group('Safety center', () {
    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      for (final scale in [1.15, 2.4]) {
        testWidgets('fits on your phone ($name, ${scale}x)', (t) async {
          final client = fakeClient(_safetyApi());
          await _show(t, ProviderScope(overrides: [apiClientProvider.overrideWithValue(client)], child: _app(const SafetyScreen(), theme: theme, scale: scale)));
          await t.pumpAndSettle();
          expect(find.text('Before you meet'), findsOneWidget);
          for (final k in ['new_plan', 'add_contact', 'my_reports']) {
            await _reach(t, k);
          }
          expect(t.takeException(), isNull);
          await _end(t);
        });
      }
    }

    testWidgets('its sections are headed and sit on the shared page', (t) async {
      final client = fakeClient(_safetyApi());
      await _show(t, ProviderScope(overrides: [apiClientProvider.overrideWithValue(client)], child: _app(const SafetyScreen())), size: const Size(400, 2400));
      await t.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      for (final h in ['Before you meet', 'Date plans', 'People you trust']) {
        expect(find.text(h), findsOneWidget, reason: h);
      }
      expect(find.byKey(const Key('contact_c1')), findsOneWidget);
      expect(find.byKey(const Key('plan_p1')), findsOneWidget);
      await _end(t);
    });

    testWidgets('while it loads, the sections keep their shape with skeleton rows', (t) async {
      final client = fakeClient((o) => Completer<Reply>().future);
      await _show(t, ProviderScope(overrides: [apiClientProvider.overrideWithValue(client)], child: _app(const SafetyScreen())), size: const Size(400, 2400));
      expect(find.byType(SkeletonRow), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await _end(t);
    });

    testWidgets('with nobody added yet it still offers to add someone', (t) async {
      final client = fakeClient(_safetyApi(contacts: false, plans: false));
      await _show(t, ProviderScope(overrides: [apiClientProvider.overrideWithValue(client)], child: _app(const SafetyScreen())), size: const Size(400, 2400));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('add_contact')), findsOneWidget);
      expect(find.text('No plans right now.'), findsOneWidget);
      await _end(t);
    });

    testWidgets('three trusted people is the most: the add button goes away', (t) async {
      final client = fakeClient((o) async {
        if (o.path == '/safety/contacts') {
          return Reply(200, {
            'contacts': [for (var i = 0; i < 3; i++) {'id': 'c$i', 'name': 'Person $i', 'email': 'p$i@example.org', 'confirmed': true}]
          });
        }
        if (o.path == '/safety/plans') return Reply(200, {'plans': <Map<String, dynamic>>[]});
        return Reply(404);
      });
      await _show(t, ProviderScope(overrides: [apiClientProvider.overrideWithValue(client)], child: _app(const SafetyScreen())), size: const Size(400, 2400));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('add_contact')), findsNothing);
      await _end(t);
    });
  });

  group('Edit profile', () {
    Future<List<Map<String, dynamic>>> pumpEdit(WidgetTester t, {ThemeData? theme, double scale = 1.15, Size size = _phone}) async {
      final patches = <Map<String, dynamic>>[];
      final client = fakeClient((o) async {
        if (o.path == '/users/me' && o.method == 'PATCH') {
          patches.add(Map<String, dynamic>.from(o.data as Map));
          return Reply(200, {'ref': 'r', 'mode': 'open', 'display_name': 'New name', 'age': 29});
        }
        return Reply(404);
      });
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('HOME'))),
        GoRoute(path: '/edit', builder: (_, _) => const EditProfileScreen()),
      ]);
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(client), meProvider.overrideWith((ref) async => _me())],
        child: MaterialApp.router(
          theme: theme ?? AppTheme.light(),
          builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
          routerConfig: router,
        ),
      ));
      await t.pump();
      router.push('/edit');
      await t.pumpAndSettle();
      return patches;
    }

    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      for (final scale in [1.15, 2.4]) {
        testWidgets('fits on your phone ($name, ${scale}x)', (t) async {
          await pumpEdit(t, theme: theme, scale: scale);
          await _reach(t, 'save_profile');
          expect(t.takeException(), isNull);
          await _end(t);
        });
      }
    }

    testWidgets('its sections are headed cards', (t) async {
      await pumpEdit(t, size: const Size(400, 3600));
      for (final h in ['Photos', 'About you', 'Who you want to meet', 'Interests', 'Location']) {
        expect(find.text(h), findsOneWidget, reason: h);
      }
      expect(find.byType(SettingsGroup), findsWidgets);
      await _end(t);
    });

    testWidgets('the interests note no longer hides in the heading', (t) async {
      await pumpEdit(t, size: const Size(400, 3600));
      expect(find.text('Interests'), findsOneWidget);
      expect(find.text('Shown even when you are incognito.'), findsOneWidget);
      await _end(t);
    });

    testWidgets('it starts with what is already there, and saving sends what was typed', (t) async {
      final patches = await pumpEdit(t, size: const Size(400, 3600));
      expect(find.widgetWithText(TextField, 'Maya'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Maya'), 'Maya R');
      await t.tap(find.byKey(const Key('save_profile')));
      await t.pumpAndSettle();
      expect(patches, hasLength(1));
      expect(patches.single['display_name'], 'Maya R');
      expect(patches.single['tags'], ['coffee', 'film']);
      expect(patches.single['gender'], 'woman');
      expect(patches.single.containsKey('looking_for'), isFalse, reason: 'the stored looking-for value is no longer collected');
      expect(find.text('Looking for'), findsNothing);
      expect(find.text('HOME'), findsOneWidget, reason: 'saving goes back');
      await _end(t);
    });

    testWidgets('adding an interest shows it as a chip', (t) async {
      await pumpEdit(t, size: const Size(400, 3600));
      await t.enterText(find.byKey(const Key('tag_input')), 'jazz');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(find.widgetWithText(InputChip, 'jazz'), findsOneWidget);
      await _end(t);
    });
  });
}
