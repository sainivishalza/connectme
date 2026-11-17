import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/discovery/widgets/profile_sheet.dart';
import 'package:connectme/features/discovery/widgets/profile_tile.dart';
import 'package:connectme/shared/widgets/avatar.dart';
import 'package:dio/dio.dart' show RequestOptions;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';
import 'swipe_deck_test.dart' show person, png;

PublicProfile ana() => PublicProfile.fromJson(person('a', 'Ana', photos: ['/media/photos/a']));
Map<String, dynamic> anon() => {
      'ref': 'x',
      'mode': 'incognito',
      'anonymous': true,
      'photos': <String>[],
      'tags': ['jazz'],
      'distance': 'within 5 km',
    };

/// Nearby with the real providers over a fake API, so a refetch is visible.
class Rig {
  Rig(this.t, {this.swipe, this.block, this.report, List<Map<String, dynamic>>? people}) : list = people ?? [person('a', 'Ana', photos: ['/media/photos/a']), person('b', 'Bea')];
  final WidgetTester t;
  final Future<Reply> Function(RequestOptions)? swipe, block, report;
  final List<Map<String, dynamic>> list;
  late FakeAdapter api;

  Future<void> pump({double width = 390, double textScale = 1.0, ThemeData? theme}) async {
    t.view.physicalSize = Size(width, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final client = fakeClient((o) async {
      if (o.path == '/users/nearby') return Reply(200, {'results': list});
      if (o.path == '/matching/swipe') return swipe == null ? Reply(200, {'matched': false}) : swipe!(o);
      if (o.path == '/moderation/blocks') return block == null ? Reply(204) : block!(o);
      if (o.path == '/moderation/reports') return report == null ? Reply(204) : report!(o);
      return Reply(404);
    });
    api = client.dio.httpClientAdapter as FakeAdapter;
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: NearbyList())),
      GoRoute(path: '/chats/:id', builder: (_, s) => Scaffold(body: Text('CHAT ${s.pathParameters['id']}'))),
      GoRoute(path: '/profile/premium', builder: (_, _) => const Scaffold(body: Text('PLANS'))),
    ]);
    await t.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(client), photoBytesProvider.overrideWith((ref, path) async => png)],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light(),
        routerConfig: router,
        builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
      ),
    ));
    await t.pumpAndSettle();
  }

  Future<void> open(int tile) async {
    await t.tap(find.byType(ProfileTile).at(tile));
    await t.pumpAndSettle();
  }

  int count(String path) => api.count(path);
}

/// Scrolls a row clear of the floating Pass and Like bar, the way a member would.
Future<void> reveal(WidgetTester t, Finder f) async {
  // The profile is a lazy list, so a row far down has to be scrolled towards first.
  await t.scrollUntilVisible(f, 200, scrollable: find.descendant(of: find.byKey(const Key('profile_sheet')), matching: find.byType(Scrollable)).first);
  await t.drag(find.byKey(const Key('profile_sheet')), const Offset(0, -150));
  await t.pumpAndSettle();
}

void main() {
  group('safety: anyone you are shown can be blocked or reported from their profile', () {
    testWidgets('both rows are there, for a visible and for an anonymous profile', (t) async {
      final r = Rig(t, people: [person('a', 'Ana'), anon()]);
      await r.pump();
      for (final tile in [0, 1]) {
        await r.open(tile);
        await t.scrollUntilVisible(find.text('Block'), 200, scrollable: find.descendant(of: find.byKey(const Key('profile_sheet')), matching: find.byType(Scrollable)));
        expect(find.text('Block'), findsOneWidget);
        expect(find.text('Report'), findsOneWidget);
        expect(find.text("They won't know you reported them"), findsOneWidget);
        await t.tapAt(const Offset(10, 10)); // the barrier
        await t.pumpAndSettle();
      }
    });

    testWidgets('reporting asks for a reason, files it against the profile, and thanks the member', (t) async {
      final r = Rig(t);
      await r.pump();
      await r.open(0);
      await reveal(t, find.text('Report'));
      await t.tap(find.text('Report'));
      await t.pumpAndSettle();
      await t.tap(find.text('Scam'));
      await t.pumpAndSettle();
      final sent = r.api.requests.firstWhere((o) => o.path == '/moderation/reports');
      expect(sent.data, containsPair('ref', 'a'));
      expect(sent.data, containsPair('reason', 'scam'));
      expect(find.text('Thanks. Our team will review this.'), findsOneWidget);
      expect(find.byKey(const Key('profile_sheet')), findsOneWidget, reason: 'the profile stays open after a report');
    });

    testWidgets('closing the reason list without choosing sends nothing', (t) async {
      final r = Rig(t);
      await r.pump();
      await r.open(0);
      await reveal(t, find.text('Report'));
      await t.tap(find.text('Report'));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      expect(r.count('/moderation/reports'), 0);
    });

    testWidgets('a report that fails says so and does not claim it was sent', (t) async {
      final r = Rig(t, report: (_) async => Reply(500, {'error': 'internal error'}));
      await r.pump();
      await r.open(0);
      await reveal(t, find.text('Report'));
      await t.tap(find.text('Report'));
      await t.pumpAndSettle();
      await t.tap(find.text('Spam'));
      await t.pumpAndSettle();
      expect(find.text('Thanks. Our team will review this.'), findsNothing);
    });

    testWidgets('blocking confirms first, blocks, closes the profile and refreshes Nearby', (t) async {
      final r = Rig(t);
      await r.pump();
      await r.open(0);
      final before = r.count('/users/nearby');
      await reveal(t, find.text('Block'));
      await t.tap(find.text('Block'));
      await t.pumpAndSettle();
      expect(find.text('Block Ana?'), findsOneWidget);
      expect(r.count('/moderation/blocks'), 0, reason: 'nothing happens until the member confirms');
      await t.tap(find.widgetWithText(FilledButton, 'Block'));
      await t.pumpAndSettle();
      expect(r.api.requests.firstWhere((o) => o.path == '/moderation/blocks').data, containsPair('ref', 'a'));
      expect(find.byKey(const Key('profile_sheet')), findsNothing, reason: 'the profile closes');
      expect(r.count('/users/nearby'), greaterThan(before), reason: 'Nearby is fetched again');
    });

    testWidgets('cancelling the block confirmation changes nothing', (t) async {
      final r = Rig(t);
      await r.pump();
      await r.open(0);
      await reveal(t, find.text('Block'));
      await t.tap(find.text('Block'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(r.count('/moderation/blocks'), 0);
      expect(find.byKey(const Key('profile_sheet')), findsOneWidget);
    });

    testWidgets('an anonymous profile is blocked without naming it', (t) async {
      final r = Rig(t, people: [anon()]);
      await r.pump();
      await r.open(0);
      await reveal(t, find.text('Block'));
      await t.tap(find.text('Block'));
      await t.pumpAndSettle();
      expect(find.text('Block this person?'), findsOneWidget);
    });
  });

  group('deciding from a profile opened in Nearby', () {
    testWidgets('a floating Pass and Like stay in view while the profile scrolls', (t) async {
      final r = Rig(t);
      await r.pump();
      await r.open(0);
      expect(find.byTooltip('Pass'), findsOneWidget);
      expect(find.byTooltip('Like'), findsOneWidget);
      final y = t.getCenter(find.byTooltip('Like')).dy;
      await t.drag(find.byKey(const Key('profile_sheet')), const Offset(0, -300));
      await t.pumpAndSettle();
      expect(t.getCenter(find.byTooltip('Like')).dy, y, reason: 'the bar does not scroll away');
    });

    testWidgets('the last rows are never hidden behind the bar, however short the profile', (t) async {
      for (final height in [700.0, 900.0, 1400.0]) {
        final r = Rig(t);
        await r.pump();
        t.view.physicalSize = Size(390, height);
        await t.pumpAndSettle();
        await r.open(0);
        await t.scrollUntilVisible(find.byKey(const Key('report_profile')), 100,
            scrollable: find.descendant(of: find.byKey(const Key('profile_sheet')), matching: find.byType(Scrollable)).first);
        await t.pumpAndSettle();
        final bar = t.getRect(find.byKey(const Key('decision_bar')));
        final report = t.getRect(find.byKey(const Key('report_profile')));
        expect(report.bottom, lessThanOrEqualTo(bar.top + 1), reason: 'at $height px high the Report row ends above the bar');
        await t.tapAt(const Offset(10, 10));
        await t.pumpAndSettle();
      }
    });

    testWidgets('liking sends the swipe, closes the profile and refreshes Nearby', (t) async {
      final r = Rig(t);
      await r.pump();
      await r.open(0);
      final before = r.count('/users/nearby');
      await t.tap(find.byTooltip('Like'));
      await t.pumpAndSettle();
      final sent = r.api.requests.firstWhere((o) => o.path == '/matching/swipe');
      expect(sent.data, {'target_ref': 'a', 'action': 'like'});
      expect(find.byKey(const Key('profile_sheet')), findsNothing);
      expect(r.count('/users/nearby'), greaterThan(before));
      expect(find.byKey(const Key('match_title')), findsNothing);
    });

    testWidgets('passing sends a pass', (t) async {
      final r = Rig(t);
      await r.pump();
      await r.open(0);
      await t.tap(find.byTooltip('Pass'));
      await t.pumpAndSettle();
      expect(r.api.requests.firstWhere((o) => o.path == '/matching/swipe').data, {'target_ref': 'a', 'action': 'pass'});
    });

    testWidgets('a like that completes a match shows the match and can open the chat', (t) async {
      final r = Rig(t, swipe: (_) async => Reply(200, {'matched': true, 'match_id': 'm9'}));
      await r.pump();
      await r.open(0);
      await t.tap(find.byTooltip('Like'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('match_title')), findsOneWidget);
      await t.tap(find.text('Say hi'));
      await t.pumpAndSettle();
      expect(find.text('CHAT m9'), findsOneWidget);
    });

    testWidgets('the daily limit offers plans and leaves the profile open', (t) async {
      final r = Rig(t, swipe: (_) async => Reply(402, {'error': 'daily like limit reached'}));
      await r.pump();
      await r.open(0);
      await t.tap(find.byTooltip('Like'));
      await t.pumpAndSettle();
      expect(find.text('daily like limit reached'), findsOneWidget);
      expect(find.byKey(const Key('profile_sheet')), findsOneWidget);
      await t.tap(find.text('See plans'));
      await t.pumpAndSettle();
      expect(find.text('PLANS'), findsOneWidget);
    });

    testWidgets('another failure is shown and the profile stays open', (t) async {
      final r = Rig(t, swipe: (_) async => Reply(409, {'error': 'already swiped'}));
      await r.pump();
      await r.open(0);
      await t.tap(find.byTooltip('Like'));
      await t.pumpAndSettle();
      expect(find.text('already swiped'), findsOneWidget);
      expect(find.byKey(const Key('profile_sheet')), findsOneWidget);
    });
  });

  group('layout', () {
    for (final width in [320.0, 360.0, 430.0]) {
      for (final dark in [false, true]) {
        testWidgets('no overflow at $width px, ${dark ? 'dark' : 'light'}, large text', (t) async {
          final r = Rig(t);
          await r.pump(width: width, textScale: 1.5, theme: dark ? AppTheme.dark() : AppTheme.light());
          await r.open(0);
          await reveal(t, find.text('Report'));
          expect(t.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('the sheet still works without a decision hook (opened from a list that only shows people)', (t) async {
    // Follows opens the same sheet; it has Block and Report but no Pass or Like.
    // Covered by opening the sheet directly.
    t.view.physicalSize = const Size(390, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final profile = ana();
    await t.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(fakeClient((o) async => Reply(204))), photoBytesProvider.overrideWith((ref, path) async => png)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => showProfileSheet(c, profile), child: const Text('open')))),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Like'), findsNothing);
    await reveal(t, find.text('Block'));
    expect(find.text('Block'), findsOneWidget);
  });
}
