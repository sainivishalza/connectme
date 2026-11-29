// Unread state: what is new is worked out on this phone from the newest message
// the other person sent, so it works with read receipts off and tells them nothing.
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/crypto/secret_store.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/data/chat_repository.dart';
import 'package:connectme/features/chat/data/chat_seen.dart';
import 'package:connectme/features/chat/screens/chat_list_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'chat_rig.dart';
import 'helpers.dart';

Conversation _c(String id, String title, {String subtitle = 'Open match'}) =>
    Conversation(id: id, title: title, subtitle: subtitle, isGroup: false);

Future<void> _list(WidgetTester t, List<Conversation> all, {required Set<String> unread, Set<String> started = const {}}) async {
  t.view.physicalSize = const Size(400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const ChatListScreen())]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      conversationsProvider.overrideWith((ref) async => all),
      startedChatsProvider.overrideWith((ref) async => started),
      chatNewsProvider.overrideWith((ref) async => ChatNews(incoming: unread, unread: unread)),
    ],
    child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  ));
  await t.pumpAndSettle();
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  group('what counts as unread', () {
    LatestIncoming latest(String id, {bool read = false}) => LatestIncoming(matchId: 'm', messageId: id, read: read);

    test('a message newer than the last one seen here is unread, even if the server says read', () {
      expect(isUnread(latest('b002', read: true), 'b001'), isTrue);
      expect(isUnread(latest('b002'), 'b002'), isFalse);
    });

    test('an unsent newest message does not bring the chat back', () {
      expect(isUnread(latest('b001'), 'b002'), isFalse);
    });

    test('with nothing seen on this phone yet, the server mark decides', () {
      expect(isUnread(latest('b001'), null), isTrue);
      expect(isUnread(latest('b001', read: true), null), isFalse);
    });
  });

  test('the repository reads the newest incoming messages', () async {
    final repo = ChatRepository(fakeClient((o) async {
      expect(o.path, contains('/chat/latest'));
      return Reply(200, {
        'latest': [
          {'match_id': 'm1', 'message_id': 'b007', 'read': false},
        ],
      });
    }));
    final l = (await repo.latest()).single;
    expect((l.matchId, l.messageId, l.read), ('m1', 'b007', false));
  });

  test('opening a chat marks it seen on this phone, with read receipts off too', () async {
    final secrets = MemorySecretStore();
    await secrets.write('priv.receipts', '0');
    final rig = await Rig.create(aliceSecrets: secrets);
    addTearDown(rig.container.dispose);
    final w = rig.server.fromBob(await rig.bobSays('hello'));
    await rig.load();
    await _settle();
    expect(await ChatSeen(secrets, 'alice').of(conv), w.id);
    expect(rig.server.reads, 0, reason: 'nothing is told to the other person');
  });

  test('a message arriving while the chat is open is seen as well', () async {
    final secrets = MemorySecretStore();
    final rig = await Rig.create(aliceSecrets: secrets);
    addTearDown(rig.container.dispose);
    await rig.load();
    final w = rig.server.fromBob(await rig.bobSays('still there?'));
    rig.rt.msg.add(wireJson(w));
    await _settle();
    expect(await ChatSeen(secrets, 'alice').of(conv), w.id);
  });

  testWidgets('an unread chat stands out and a read one stays quiet', (t) async {
    await _list(t, [_c('a', 'Asha'), _c('b', 'Bruno')], unread: {'a'}, started: {'a', 'b'});
    expect(find.byKey(const Key('unread_a')), findsOneWidget);
    expect(find.byKey(const Key('unread_b')), findsNothing);
    expect(find.text('New activity'), findsOneWidget);
    FontWeight weight(String name) => t.widget<Text>(find.text(name)).style!.fontWeight!;
    expect(weight('Asha'), FontWeight.w600);
    expect(weight('Bruno'), FontWeight.w500);
    // Rows are not links with arrows: the whole row opens the chat.
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('a new match who has written is a message, not just a face in the strip', (t) async {
    await _list(t, [_c('a', 'Asha')], unread: {'a'});
    expect(find.byKey(const Key('new_matches')), findsNothing);
    expect(find.byKey(const Key('unread_a')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });
}
