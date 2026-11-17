import 'dart:async';

import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/group_dates/groups_repository.dart';
import 'package:connectme/features/group_dates/screens/group_detail_screen.dart';
import 'package:connectme/shared/widgets/app_button.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

Group _group({String name = 'Friday dinner', bool ready = false, bool locked = false}) =>
    Group(id: 'g1', name: name, type: 'group', activity: 'dinner', targetSize: 4, memberCount: ready ? 4 : 2, ready: ready, locked: locked, distance: '2 km');

Future<void> _pump(
  WidgetTester t,
  Group group, {
  bool loading = false,
  ThemeData? theme,
  double textScale = 1,
  Size size = const Size(320, 704),
  Suggestions? ideas,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final client = fakeClient((o) async {
    if (o.path == '/groups/g1/venue') {
      return Reply(200, {
        'venues': ideas?.venues ?? [],
        'icebreakers': ideas?.icebreakers ?? [],
        'plan': ideas?.plan ?? [],
        'source': 'rules',
      });
    }
    return Reply(404, {'error': 'no'});
  });
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => const GroupDetailScreen(groupId: 'g1')),
    GoRoute(path: '/groups/:id/browse', builder: (_, _) => const Scaffold(body: Text('BROWSE'))),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(client),
      groupProvider('g1').overrideWith((ref) => loading ? Completer<Group>().future : Future.value(group)),
      groupMatchesProvider.overrideWith((ref) async => <GroupMatch>[]),
      nearbyProvider.overrideWith((ref) async => <PublicProfile>[]),
    ],
    child: MaterialApp.router(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      routerConfig: router,
    ),
  ));
  await t.pump();
  await t.pump();
  await t.pump(const Duration(seconds: 1));
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
}

void main() {
  group('what the group can do next', () {
    testWidgets('a group that is not full invites a friend and cannot browse yet', (t) async {
      await _pump(t, _group());
      expect(find.byKey(const Key('invite')), findsOneWidget);
      expect(find.byKey(const Key('browse')), findsNothing);
      await _end(t);
    });

    testWidgets('a full group finds groups nearby', (t) async {
      await _pump(t, _group(ready: true));
      expect(find.byKey(const Key('invite')), findsNothing);
      expect(find.byKey(const Key('browse')), findsOneWidget);
      await _end(t);
    });

    testWidgets('a matched group says it is locked, with neither button', (t) async {
      await _pump(t, _group(ready: true, locked: true));
      expect(find.text('Matched'), findsOneWidget);
      expect(find.byKey(const Key('invite')), findsNothing);
      expect(find.byKey(const Key('browse')), findsNothing);
      await _end(t);
    });

    testWidgets('Date ideas is a shared button, like the others', (t) async {
      await _pump(t, _group());
      expect(find.descendant(of: find.byKey(const Key('ideas')), matching: find.text('Date ideas')), findsOneWidget);
      expect(t.widget<AppButton>(find.byKey(const Key('ideas'))).outlined, isTrue);
      await _end(t);
    });
  });

  testWidgets('while the group loads the page keeps its shape with a skeleton, not a spinner', (t) async {
    await _pump(t, _group(), loading: true);
    expect(find.byType(SkeletonRow), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await _end(t);
  });

  group('on your phone', () {
    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      testWidgets('a long group name does not overflow at the largest text size ($name)', (t) async {
        await _pump(t, _group(name: 'The very long name of a group that plans a Friday dinner for everyone', ready: true), theme: theme, textScale: 2.4);
        expect(t.takeException(), isNull);
        await _end(t);
      });
    }

    testWidgets('many ideas scroll inside the sheet and the sheet has a drag handle', (t) async {
      final ideas = Suggestions(
        venues: [for (var i = 0; i < 8; i++) 'Venue number $i with a rather long name'],
        icebreakers: [for (var i = 0; i < 8; i++) 'Icebreaker number $i, asked in a longer way'],
        plan: [for (var i = 0; i < 4; i++) 'Step $i of the day'],
        source: 'rules',
      );
      await _pump(t, _group(), ideas: ideas);
      await t.tap(find.byKey(const Key('ideas')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.text('A plan for the day'), findsOneWidget);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(t.widget<BottomSheet>(find.byType(BottomSheet)).showDragHandle, isTrue);
      expect(t.takeException(), isNull);
      await _end(t);
    });

    testWidgets('the invite sheet names its send button for screen readers', (t) async {
      await _pump(t, _group());
      await t.tap(find.byKey(const Key('invite')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byTooltip('Send invitation'), findsOneWidget);
      await _end(t);
    });
  });
}
