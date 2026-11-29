// When one person starts truth or dare, the other has to be told: the chat shows
// a line with a way in, and takes it away when the game ends.
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/screens/chat_screen.dart';
import 'package:connectme/features/games/games_repository.dart';
import 'package:connectme/features/games/widgets/game_join_line.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'chat_rig.dart';
import 'helpers.dart';

class _Games extends GamesRepository {
  _Games() : super(fakeClient((o) async => Reply(404)));
  TdState state = TdState(active: false);
  var asked = 0;
  @override
  Future<TdState> tdState(String matchId) async {
    asked++;
    return state;
  }
}

Future<(FakeRealtime, List<String>)> _pump(WidgetTester t, _Games games) async {
  final rt = FakeRealtime();
  final went = <String>[];
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Column(children: [GameJoinLine(matchId: 'm1')]))),
    GoRoute(path: '/td/:id', builder: (_, s) {
      went.add(s.pathParameters['id']!);
      return const Scaffold(body: Text('GAME'));
    }),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [gamesRepositoryProvider.overrideWithValue(games), realtimeProvider.overrideWithValue(rt)],
    child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  ));
  await t.pump();
  await t.pump();
  return (rt, went);
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('no game, no line', (t) async {
    final games = _Games();
    await _pump(t, games);
    expect(games.asked, 1);
    expect(find.byKey(const Key('game_join_line')), findsNothing);
    await _done(t);
  });

  testWidgets('a game that starts appears at once, and Join opens it', (t) async {
    final games = _Games();
    final (rt, went) = await _pump(t, games);
    expect(rt.watching, contains('game:m1'));

    games.state = TdState(active: true, round: 1);
    rt.sig.add('game:m1');
    await t.pump(const Duration(milliseconds: 200));
    await t.pump();
    expect(find.text('Truth or dare is on'), findsOneWidget);

    await t.tap(find.byKey(const Key('game_join')));
    await t.pumpAndSettle();
    expect(went, ['m1']);
    await _done(t);
  });

  testWidgets('it says when it is your turn, and goes when the game ends', (t) async {
    final games = _Games()..state = TdState(active: true, yourTurn: true);
    final (rt, _) = await _pump(t, games);
    expect(find.text('Truth or dare: your turn'), findsOneWidget);

    games.state = TdState(active: false);
    rt.sig.add('game:m1');
    await t.pump(const Duration(milliseconds: 200));
    await t.pump();
    expect(find.byKey(const Key('game_join_line')), findsNothing);
    await _done(t);
  });

  testWidgets('a one-to-one chat carries the line; a group chat does not', (t) async {
    for (final group in [false, true]) {
      final games = _Games()..state = TdState(active: true);
      final rig = await Rig.create(overrides: [gamesRepositoryProvider.overrideWithValue(games)]);
      addTearDown(rig.container.dispose);
      await t.pumpWidget(UncontrolledProviderScope(
        container: rig.container,
        child: MaterialApp(theme: AppTheme.light(), home: ChatScreen(key: ValueKey(group), convId: conv, isGroup: group)),
      ));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('game_join_line')), group ? findsNothing : findsOneWidget, reason: 'group: $group');
      await _done(t);
    }
  });
}
