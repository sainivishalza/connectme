import 'package:connectme/core/models.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/group_dates/groups_repository.dart';
import 'package:connectme/features/group_dates/screens/groups_screen.dart';
import 'package:connectme/features/group_dates/widgets/group_card.dart';
import 'package:connectme/shared/widgets/app_button.dart';
import 'package:connectme/shared/widgets/pill_tabs.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Group _group({String id = 'g1', String name = 'Friday dinner', int members = 2, int target = 4, bool ready = false, String type = 'group'}) =>
    Group(id: id, name: name, type: type, activity: 'dinner', targetSize: target, memberCount: members, ready: ready, locked: false, distance: '2 km');

Future<List<String>> _pump(
  WidgetTester t, {
  List<Group> groups = const [],
  List<GroupInvite> invites = const [],
  List<GroupMatch> matches = const [],
  ThemeData? theme,
  double textScale = 1,
}) async {
  final went = <String>[];
  t.view.physicalSize = const Size(800, 1800);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => const GroupsScreen()),
    GoRoute(path: '/groups/new', builder: (_, _) {
      went.add('new');
      return const Scaffold(body: Text('NEW GROUP'));
    }),
    GoRoute(path: '/groups/:id', builder: (_, s) {
      went.add('group ${s.pathParameters['id']}');
      return const Scaffold(body: Text('GROUP'));
    }),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      myGroupsProvider.overrideWith((ref) async => groups),
      groupInvitesProvider.overrideWith((ref) async => invites),
      groupMatchesProvider.overrideWith((ref) async => matches),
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
  return went;
}

void main() {
  group('tabs', () {
    testWidgets('use the shared pill tabs', (t) async {
      await _pump(t);
      expect(find.byType(PillTabBar), findsOneWidget);
      for (final tab in ['My groups', 'Invites', 'Matches']) {
        expect(find.text(tab), findsOneWidget, reason: tab);
      }
    });
  });

  group('my groups', () {
    testWidgets('with none, explains and offers one way to plan one', (t) async {
      final went = await _pump(t);
      expect(find.text('No groups yet'), findsOneWidget);
      expect(find.byType(AppButton), findsNothing, reason: 'the floating button is the only start button');
      await t.tap(find.byKey(const Key('new_group')));
      await t.pumpAndSettle();
      expect(went, ['new']);
    });

    testWidgets('the floating button still starts a new group', (t) async {
      final went = await _pump(t, groups: [_group()]);
      await t.tap(find.byKey(const Key('new_group')));
      await t.pumpAndSettle();
      expect(went, ['new']);
    });

    testWidgets('a card shows the facts as pills and how many seats are taken', (t) async {
      await _pump(t, groups: [_group(members: 2, target: 4)]);
      expect(find.text('Friday dinner'), findsOneWidget);
      expect(find.text('Group date'), findsOneWidget);
      expect(find.text('dinner'), findsOneWidget);
      expect(find.text('2 km'), findsOneWidget);
      expect(find.text('Waiting for 2 more'), findsOneWidget);
      final seats = t.widgetList<Container>(find.descendant(of: find.byKey(const Key('group_seats')), matching: find.byType(Container)));
      final dots = seats.where((c) => c.constraints?.maxWidth == 11).toList();
      expect(dots, hasLength(4), reason: 'one dot per place');
      final filled = dots.where((c) => (c.decoration as BoxDecoration).color != Colors.transparent).length;
      expect(filled, 2);
    });

    testWidgets('a full group says Complete', (t) async {
      await _pump(t, groups: [_group(members: 4, target: 4, ready: true)]);
      expect(find.text('Complete'), findsOneWidget);
      expect(find.textContaining('Waiting for'), findsNothing);
    });

    testWidgets('the last card can be scrolled clear of the New group button', (t) async {
      await _pump(t, groups: [for (var i = 0; i < 8; i++) _group(id: 'g$i', name: 'Group $i')]);
      final list = find.byType(Scrollable).first;
      await t.drag(list, const Offset(0, -3000));
      await t.pumpAndSettle();
      final last = t.getRect(find.text('Group 7'));
      final button = t.getRect(find.byKey(const Key('new_group')));
      expect(last.bottom, lessThanOrEqualTo(button.top + 1), reason: 'the last card ends above the button');
    });

    testWidgets('a double date is labelled as one, and tapping a card opens it', (t) async {
      final went = await _pump(t, groups: [_group(type: 'double', target: 2, members: 1)]);
      expect(find.text('Double date'), findsOneWidget);
      await t.tap(find.text('Friday dinner'));
      await t.pumpAndSettle();
      expect(went, ['group g1']);
    });
  });

  group('invites', () {
    final invite = GroupInvite(id: 'i1', groupId: 'g9', groupName: 'Sunday hike', activity: 'hiking', type: 'group');

    testWidgets('show who is asking, for what, and both answers', (t) async {
      await _pump(t, invites: [invite]);
      await t.tap(find.text('Invites'));
      await t.pumpAndSettle();
      expect(find.text('Sunday hike'), findsOneWidget);
      expect(find.text('Group date, hiking'), findsOneWidget);
      expect(find.byKey(const Key('accept_i1')), findsOneWidget);
      expect(find.byKey(const Key('decline_i1')), findsOneWidget);
      expect(find.text('Join'), findsOneWidget);
      expect(find.text('Decline'), findsOneWidget);
    });

    testWidgets('with none, says what will appear here', (t) async {
      await _pump(t);
      await t.tap(find.text('Invites'));
      await t.pumpAndSettle();
      expect(find.text('No invitations'), findsOneWidget);
      expect(find.textContaining('invites you to a group'), findsOneWidget);
    });
  });

  group('matches', () {
    testWidgets('with none, points at what to do', (t) async {
      await _pump(t);
      await t.tap(find.text('Matches'));
      await t.pumpAndSettle();
      expect(find.text('No group matches yet'), findsOneWidget);
    });
  });

  group('loading', () {
    testWidgets('a list keeps its shape with skeleton rows while it loads', (t) async {
      t.view.physicalSize = const Size(800, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          myGroupsProvider.overrideWith((ref) => Future<List<Group>>.delayed(const Duration(hours: 1), () => <Group>[])),
          groupInvitesProvider.overrideWith((ref) async => <GroupInvite>[]),
          groupMatchesProvider.overrideWith((ref) async => <GroupMatch>[]),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const GroupsScreen()),
      ));
      await t.pump();
      expect(find.byType(SkeletonRow), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(hours: 2)); // let the pending timer fire before the test ends
    });
  });

  group('in both themes and at the largest text size', () {
    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      testWidgets('groups and invites ($name)', (t) async {
        await _pump(t,
            theme: theme,
            textScale: 2.4,
            groups: [_group(name: 'A very long group name for the Friday night dinner with everybody')],
            invites: [GroupInvite(id: 'i1', groupId: 'g', groupName: 'An invitation with a very long name too', activity: 'bar_crawl', type: 'double')]);
        await t.tap(find.text('Invites'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }
  });

  test('every activity has an icon', () {
    for (final a in ActivityPicker.activities) {
      expect(GroupCard.iconFor(a), isNotNull, reason: a);
    }
  });
}
