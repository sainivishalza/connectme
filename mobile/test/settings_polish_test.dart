import 'dart:async';

import 'package:connectme/core/providers.dart';
import 'package:connectme/core/settings/display_settings.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/app_lock/app_lock_screen.dart';
import 'package:connectme/features/push/screens/notifications_screen.dart';
import 'package:connectme/features/settings/appearance_screen.dart';
import 'package:connectme/features/settings/chat_privacy_screen.dart';
import 'package:connectme/shared/widgets/brand_hero.dart';
import 'package:connectme/shared/widgets/settings_kit.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'appearance_test.dart' show MemoryDisplayStore;
import 'chat_rig.dart';
import 'helpers.dart';

/// The owner's phone: 320 dp wide, text 1.15x.
const _phone = Size(320, 704);

Future<void> _show(WidgetTester t, Widget app, {Size size = _phone}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(app);
  await t.pump(const Duration(seconds: 1));
}

Widget _app(Widget home, {ThemeData? theme, double scale = 1.15, List<Override> overrides = const [], ProviderContainer? container}) {
  final app = MaterialApp(
    theme: theme ?? AppTheme.light(),
    builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
    home: home,
  );
  return container != null ? UncontrolledProviderScope(container: container, child: app) : ProviderScope(overrides: overrides, child: app);
}

Handler _push() => (o) async {
      if (o.path == '/push/prefs' && o.method == 'GET') {
        return Reply(200, {
          'prefs': {'messages': true, 'matches': true, 'calls': true, 'comments': true},
          'devices': 0,
        });
      }
      return Reply(404);
    };

/// Scrolls the page until the row is built and on screen (lists build rows lazily).
Future<void> _reach(WidgetTester t, String key) async {
  await t.scrollUntilVisible(find.byKey(Key(key)), 150, scrollable: find.byType(Scrollable).first);
  expect(find.byKey(Key(key)), findsOneWidget, reason: key);
}

void main() {
  group('the settings kit', () {
    testWidgets('a page has a title, an intro, and its groups, on the soft background', (t) async {
      await _show(
        t,
        MaterialApp(
          theme: AppTheme.light(),
          home: const SettingsPage(
            title: 'A page',
            intro: 'What this page is for.',
            children: [
              SettingsHeading('Heading'),
              SettingsGroup(children: [ListTile(title: Text('One')), ListTile(title: Text('Two'))]),
              SettingsNote('A quiet note.'),
            ],
          ),
        ),
      );
      for (final s in ['A page', 'What this page is for.', 'Heading', 'One', 'Two', 'A quiet note.']) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.byType(PageSurface), findsOneWidget);
    });

    testWidgets('a group puts a hairline between its rows, not around them', (t) async {
      await _show(
        t,
        MaterialApp(theme: AppTheme.light(), home: const Scaffold(body: SettingsGroup(children: [Text('a'), Text('b'), Text('c')]))),
      );
      expect(find.byType(Divider), findsNWidgets(2));
    });

    testWidgets('a group of one has no divider', (t) async {
      await _show(t, MaterialApp(theme: AppTheme.light(), home: const Scaffold(body: SettingsGroup(children: [Text('a')]))));
      expect(find.byType(Divider), findsNothing);
    });

    testWidgets('a page can show something else while it loads', (t) async {
      await _show(t, MaterialApp(theme: AppTheme.light(), home: const SettingsPage(title: 'Loading', body: SkeletonList(count: 2))));
      expect(find.byType(SkeletonRow), findsWidgets);
      expect(find.byType(ListView), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('on your phone, in both themes and at the largest text size', () {
    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      for (final scale in [1.15, 2.4]) {
        testWidgets('Appearance ($name, ${scale}x)', (t) async {
          final c = ProviderContainer(overrides: [displayStoreProvider.overrideWithValue(MemoryDisplayStore())]);
          addTearDown(c.dispose);
          await _show(t, _app(const AppearanceScreen(), theme: theme, scale: scale, container: c));
          expect(find.text('Theme'), findsOneWidget);
          await _reach(t, 'reduce_motion');
          expect(t.takeException(), isNull);
        });

        testWidgets('Chat privacy ($name, ${scale}x)', (t) async {
          final rig = await Rig.create();
          addTearDown(rig.container.dispose);
          await _show(t, _app(const ChatPrivacyScreen(), theme: theme, scale: scale, container: rig.container));
          await _reach(t, 'privacy_receipts');
          await _reach(t, 'privacy_typing');
          expect(t.takeException(), isNull);
        });

        testWidgets('Notifications ($name, ${scale}x)', (t) async {
          final client = fakeClient(_push());
          await _show(t, _app(const NotificationsScreen(), theme: theme, scale: scale, overrides: [apiClientProvider.overrideWithValue(client)]));
          for (final k in ['pref_messages', 'pref_matches', 'pref_calls', 'pref_comments', 'pref_digest', 'pref_quiet']) {
            await _reach(t, k);
          }
          expect(t.takeException(), isNull);
        });
      }
    }
  });

  group('Appearance', () {
    testWidgets('the theme chips keep their icon clear of a tick when selected', (t) async {
      final c = ProviderContainer(overrides: [displayStoreProvider.overrideWithValue(MemoryDisplayStore())]);
      addTearDown(c.dispose);
      await _show(t, _app(const AppearanceScreen(), container: c));
      final chips = t.widgetList<ChoiceChip>(find.descendant(of: find.byKey(const Key('theme_mode')), matching: find.byType(ChoiceChip)));
      expect(chips, hasLength(3));
      for (final chip in chips) {
        expect(chip.showCheckmark, isFalse);
        expect(chip.avatar, isNotNull);
      }
    });
  });

  group('Notifications', () {
    testWidgets('loads as skeleton rows, not a spinner', (t) async {
      final client = fakeClient((o) => Completer<Reply>().future);
      await _show(t, _app(const NotificationsScreen(), overrides: [apiClientProvider.overrideWithValue(client)]));
      expect(find.byType(SkeletonRow), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a failure offers to try again, inside the same page', (t) async {
      final client = fakeClient((o) async => Reply(500, {'error': 'nope'}));
      await _show(t, _app(const NotificationsScreen(), overrides: [apiClientProvider.overrideWithValue(client)]));
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('its choices sit in headed groups', (t) async {
      final client = fakeClient(_push());
      await _show(t, _app(const NotificationsScreen(), overrides: [apiClientProvider.overrideWithValue(client)]), size: const Size(400, 1400));
      for (final h in ['Alerts', 'By email']) {
        expect(find.text(h), findsOneWidget, reason: h);
      }
      expect(find.byType(SettingsGroup), findsWidgets);
      expect(find.text('Quiet hours'), findsOneWidget, reason: 'one name, on the switch, not repeated as a heading');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2)); // let the page's timers run out
    });
  });

  group('App lock', () {
    testWidgets('its sections are groups on the shared page', (t) async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await _show(t, _app(const AppLockScreen(), container: rig.container));
      expect(find.byKey(const Key('applock_switch')), findsOneWidget);
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.byType(SettingsGroup), findsWidgets);
      expect(t.takeException(), isNull);
    });
  });
}
