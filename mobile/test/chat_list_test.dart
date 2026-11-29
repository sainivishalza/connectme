import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/crypto/secret_store.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/data/message_cache.dart';
import 'package:connectme/features/chat/data/chat_repository.dart';
import 'package:connectme/features/chat/screens/chat_list_screen.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Conversation _c(String id, String title, {String subtitle = '', bool group = false, DateTime? ends, bool kept = false}) =>
    Conversation(id: id, title: title, subtitle: subtitle, isGroup: group, randomExpiresAt: ends, randomKeptByMe: kept);

/// [started] is the set of chats with messages on this device; by default a test's chat
/// "has been started" when it was given a subtitle.
Future<List<String>> _pump(WidgetTester t, List<Conversation> list, {ThemeData? theme, double textScale = 1, Set<String>? started}) async {
  final went = <String>[];
  t.view.physicalSize = const Size(800, 1800);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => const ChatListScreen()),
    GoRoute(path: '/chats/:id', builder: (_, s) {
      went.add('chat ${s.pathParameters['id']}');
      return const Scaffold(body: Text('CHAT'));
    }),
    GoRoute(path: '/discover', builder: (_, _) {
      went.add('discover');
      return const Scaffold(body: Text('DISCOVER'));
    }),
    GoRoute(path: '/search', builder: (_, _) {
      went.add('search');
      return const Scaffold(body: Text('SEARCH'));
    }),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      conversationsProvider.overrideWith((ref) async => list),
      startedChatsProvider.overrideWith((ref) async => started ?? {for (final c in list) if (c.subtitle.isNotEmpty) c.id}),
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
  testWidgets('a chat that already has messages does not ask you to say hello', (t) async {
    await _pump(t, [_c('a', 'Bruno')], started: {'a'});
    expect(find.text('Say hello'), findsNothing);
    expect(find.text('Open to read your messages'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  group('how the list is split', () {
    test('people you have not written to go in the strip, the rest below', () {
      final rows = chatRows([_c('a', 'Ana'), _c('b', 'Ben'), _c('c', 'Cleo')], {'a', 'c'});
      expect(rows, hasLength(4)); // strip, heading, two chats
    });

    test('with only new matches there is a strip and no heading', () {
      expect(chatRows([_c('a', 'Ana'), _c('b', 'Ben')], {}), hasLength(1));
    });

    test('with only started chats there is no strip', () {
      expect(chatRows([_c('a', 'Ana')], {'a'}), hasLength(1));
    });

    test('a group is never a "new match", even with nothing said yet', () {
      expect(chatRows([_c('g', 'Friday dinner', group: true)], {}), hasLength(1));
    });

    test('nothing in, nothing out', () => expect(chatRows([], {}), isEmpty));

    test('a match with a bio line but no messages is still a new match (the line is not a message)', () {
      final rows = chatRows([_c('a', 'Ana', subtitle: '82% match, Loves jazz')], {});
      expect(rows.single.runtimeType.toString(), '_NewMatches');
    });
  });

  group('the screen', () {
    testWidgets('shows new matches as faces with a count, and started chats below', (t) async {
      await _pump(t, [_c('a', 'Ana', subtitle: 'See you at 8'), _c('b', 'Ben'), _c('c', 'Cleo')]);
      expect(find.byKey(const Key('new_matches')), findsOneWidget);
      expect(find.text('New matches'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.byKey(const Key('new_match_b')), findsOneWidget);
      expect(find.byKey(const Key('new_match_c')), findsOneWidget);
      expect(find.text('Messages'), findsOneWidget);
      expect(find.text('See you at 8'), findsOneWidget);
      expect(find.byKey(const Key('new_match_a')), findsNothing, reason: 'a started chat is not a new match');
    });

    testWidgets('a long name under a new match shrinks instead of being cut short', (t) async {
      await _pump(t, [_c('a', 'Anonymous')], started: {});
      final label = find.descendant(of: find.byKey(const Key('new_match_a')), matching: find.text('Anonymous'));
      expect(label, findsOneWidget);
      expect(find.ancestor(of: label, matching: find.byType(FittedBox)), findsOneWidget);
    });

    testWidgets('with more new matches than fit, the next face peeks in from the edge', (t) async {
      t.view.physicalSize = const Size(320, 704);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await _pump(t, [for (final n in ['a', 'b', 'c', 'd', 'e']) _c(n, 'Person $n')], started: {});
      final fourth = t.getRect(find.byKey(const Key('new_match_d')));
      expect(fourth.left, lessThan(320 - 20), reason: 'the fourth face starts inside the screen, so it shows as a hint');
      expect(fourth.left, greaterThan(200));
    });

    testWidgets('tapping a new match opens that conversation', (t) async {
      final went = await _pump(t, [_c('a', 'Ana', subtitle: 'hello'), _c('b', 'Ben')]);
      await t.tap(find.byKey(const Key('new_match_b')));
      await t.pumpAndSettle();
      expect(went.last, 'chat b');
    });

    testWidgets('tapping a started chat opens that conversation', (t) async {
      final went = await _pump(t, [_c('a', 'Ana', subtitle: 'hello'), _c('b', 'Ben')]);
      await t.tap(find.byKey(const ValueKey('a')));
      await t.pumpAndSettle();
      expect(went.last, 'chat a');
    });

    testWidgets('search opens the message search', (t) async {
      final went = await _pump(t, [_c('a', 'Ana', subtitle: 'hello')]);
      await t.tap(find.byKey(const Key('search_chats')));
      await t.pumpAndSettle();
      expect(went, ['search']);
    });

    testWidgets('with no conversations it says so and sends you to Discover', (t) async {
      final went = await _pump(t, []);
      expect(find.text('No conversations yet'), findsOneWidget);
      await t.tap(find.byKey(const Key('empty_discover')));
      await t.pumpAndSettle();
      expect(went, ['discover']);
    });

    testWidgets('an anonymous chat that ends on its own says when', (t) async {
      await _pump(t, [_c('r', 'Someone', subtitle: 'hi', ends: DateTime.now().add(const Duration(minutes: 9, seconds: 30)))]);
      expect(find.byKey(const Key('chat_ends')), findsOneWidget);
      expect(find.textContaining('Ends in 9 min'), findsOneWidget);
    });

    testWidgets('a chat you both kept shows no ending', (t) async {
      await _pump(t, [_c('r', 'Someone', subtitle: 'hi', ends: DateTime.now().add(const Duration(minutes: 9)), kept: true)]);
      expect(find.byKey(const Key('chat_ends')), findsNothing);
    });

    testWidgets('while it loads it keeps its shape with skeleton rows', (t) async {
      t.view.physicalSize = const Size(800, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [conversationsProvider.overrideWith((ref) => Future<List<Conversation>>.delayed(const Duration(hours: 1), () => []))],
        child: MaterialApp(theme: AppTheme.light(), home: const ChatListScreen()),
      ));
      await t.pump();
      expect(find.byType(SkeletonRow), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(hours: 2));
    });
  });

  group('which chats have been started', () {
    test('those with messages on this device', () async {
      final secrets = MemorySecretStore();
      final cache = MessageCache(secrets, 'me');
      expect(await cache.has('a'), isFalse);
      await cache.save('a', {
        'm1': ChatMessage(id: 'm1', fromMe: true, kind: MsgKind.text, text: 'hi', createdAt: DateTime(2026, 1, 1)),
      });
      expect(await cache.has('a'), isTrue);
      expect(await cache.has('b'), isFalse);
      await cache.clear('a');
      expect(await cache.has('a'), isFalse);
    });

    test('an emptied conversation counts as not started', () async {
      final cache = MessageCache(MemorySecretStore(), 'me');
      await cache.save('a', {});
      expect(await cache.has('a'), isFalse);
    });

    test('the list is built from the conversations and what the device holds', () async {
      final secrets = MemorySecretStore();
      final cache = MessageCache(secrets, 'me');
      await cache.save('a', {
        'm1': ChatMessage(id: 'm1', fromMe: false, kind: MsgKind.text, text: 'hello', createdAt: DateTime(2026, 1, 1)),
      });
      final c = ProviderContainer(overrides: [
        conversationsProvider.overrideWith((ref) async => [_c('a', 'Ana'), _c('b', 'Ben'), _c('g', 'Crew', group: true)]),
        messageCacheProvider.overrideWithValue(cache),
      ]);
      addTearDown(c.dispose);
      c.listen(startedChatsProvider, (_, _) {});
      expect(await c.read(startedChatsProvider.future), {'a'});
    });

    test('with no cache (signed out) nothing counts as started', () async {
      final c = ProviderContainer(overrides: [
        conversationsProvider.overrideWith((ref) async => [_c('a', 'Ana')]),
        messageCacheProvider.overrideWithValue(null),
      ]);
      addTearDown(c.dispose);
      c.listen(startedChatsProvider, (_, _) {});
      expect(await c.read(startedChatsProvider.future), isEmpty);
    });
  });

  group('the ending label', () {
    final now = DateTime(2026, 1, 1, 12);
    test('minutes, an hour or more, and under a minute', () {
      expect(_endsIn(_c('a', 'A', ends: now.add(const Duration(minutes: 5, seconds: 10))), now), 'Ends in 5 min');
      expect(_endsIn(_c('a', 'A', ends: now.add(const Duration(hours: 3))), now), 'Ends in 3 h');
      expect(_endsIn(_c('a', 'A', ends: now.add(const Duration(seconds: 30))), now), 'Ends in under a minute');
      expect(_endsIn(_c('a', 'A', ends: now.subtract(const Duration(seconds: 1))), now), 'Ending');
    });
    test('no label for an ordinary chat or one you both kept', () {
      expect(_endsIn(_c('a', 'A'), now), isNull);
      expect(_endsIn(_c('a', 'A', ends: now.add(const Duration(hours: 1)), kept: true), now), isNull);
    });
  });

  group('in both themes at the largest text size', () {
    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      testWidgets('a full list ($name)', (t) async {
        await _pump(
          t,
          [
            _c('a', 'Alexandria Montgomery-Fitzgerald', subtitle: 'A very long last line that goes on and on and on', ends: DateTime.now().add(const Duration(minutes: 3))),
            _c('b', 'Bartholomew Wellington'),
            _c('c', 'Cleo'),
            _c('g', 'Friday dinner with everyone', group: true, subtitle: 'ok'),
          ],
          theme: theme,
          textScale: 2.4,
        );
        expect(t.takeException(), isNull);
      });
    }
  });
}

String? _endsIn(Conversation c, DateTime now) => chatEndsIn(c, now);
