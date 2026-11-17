import 'dart:async';

import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/settings/activity_screen.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:connectme/shared/widgets/states.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

SignInEvent _e(String event, {String reason = '', String network = '203.0.113.0/24', DateTime? at}) =>
    SignInEvent(event: event, reason: reason, network: network, at: at ?? DateTime.now());

Future<void> _pump(
  WidgetTester t,
  Future<List<SignInEvent>> Function() load, {
  ThemeData? theme,
  double textScale = 1.15,
}) async {
  t.view.physicalSize = const Size(320, 704);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    retry: (_, _) => null, // the app has its own policy; tests should see the error at once
    overrides: [signInActivityProvider.overrideWith((ref) => load())],
    child: MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      home: const ActivityScreen(),
    ),
  ));
  await t.pump();
  await t.pump();
  await t.pump(const Duration(seconds: 1));
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(hours: 2));
}

void main() {
  group('the list', () {
    testWidgets('says what happened in plain words, newest first, with the network', (t) async {
      await _pump(t, () async => [_e('password_changed'), _e('login_failed', reason: 'bad_password'), _e('login_ok')]);
      expect(find.text('Password changed'), findsOneWidget);
      expect(find.text('Someone entered the wrong password'), findsOneWidget);
      expect(find.text('Signed in'), findsOneWidget);
      expect(find.textContaining('network 203.0.113.0/24'), findsNWidgets(3));
      final first = t.getTopLeft(find.byKey(const Key('activity_0'))).dy;
      final last = t.getTopLeft(find.byKey(const Key('activity_2'))).dy;
      expect(first, lessThan(last));
      await _end(t);
    });

    testWidgets('things that could be someone else are marked, ordinary ones are not', (t) async {
      await _pump(t, () async => [_e('login_ok'), _e('login_failed', reason: 'bad_password'), _e('token_reuse')]);
      final error = Theme.of(t.element(find.byType(ActivityScreen))).colorScheme.error;
      Color? iconColor(String key) => t.widget<Icon>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Icon))).color;
      expect(iconColor('activity_0'), isNull, reason: 'a normal sign-in is not alarming');
      expect(iconColor('activity_1'), error);
      expect(iconColor('activity_2'), error);
      await _end(t);
    });

    testWidgets('an event with no network shows just the time', (t) async {
      await _pump(t, () async => [_e('logout_all', network: '')]);
      expect(find.textContaining('network'), findsNothing);
      await _end(t);
    });
  });

  group('states', () {
    testWidgets('keeps the shape of the page while loading', (t) async {
      await _pump(t, () => Completer<List<SignInEvent>>().future);
      expect(find.byType(SkeletonRow), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await _end(t);
    });

    testWidgets('with nothing yet it says so', (t) async {
      await _pump(t, () async => []);
      expect(find.byKey(const Key('activity_empty')), findsOneWidget);
      await _end(t);
    });

    testWidgets('a failure offers to try again', (t) async {
      await _pump(t, () async => throw Exception('offline'));
      expect(find.byType(ErrorView), findsOneWidget);
      await _end(t);
    });
  });

  group('the time', () {
    testWidgets('reads Today, Yesterday, or a date', (t) async {
      late BuildContext ctx;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })));
      final now = DateTime(2026, 11, 6, 15, 0);
      expect(whenText(ctx, DateTime(2026, 11, 6, 9, 5), now: now), startsWith('Today, '));
      expect(whenText(ctx, DateTime(2026, 11, 5, 23, 50), now: now), startsWith('Yesterday, '));
      final older = whenText(ctx, DateTime(2026, 10, 1, 8, 0), now: now);
      expect(older, isNot(startsWith('Today')));
      expect(older, contains('2026'));
    });
  });

  for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
    testWidgets('does not overflow at the largest text size on your phone ($name)', (t) async {
      await _pump(t, () async => [for (final ev in ['login_ok', 'login_failed', 'password_change_failed', 'token_reuse', 'password_reset']) _e(ev)], theme: theme, textScale: 2.4);
      expect(t.takeException(), isNull);
      await _end(t);
    });
  }
}
