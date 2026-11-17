import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/crypto/secret_store.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/data/chat_privacy.dart';
import 'package:connectme/features/chat/widgets/message_bubble.dart';
import 'package:connectme/features/settings/chat_privacy_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

Future<void> _off(Rig rig, {bool receipts = true, bool typing = true}) async {
  final p = rig.container.read(chatPrivacyProvider.notifier);
  if (!receipts) await p.setReceipts(false);
  if (!typing) await p.setTyping(false);
}

void main() {
  group('read receipts', () {
    test('by default opening a chat tells the server the messages were read', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      rig.server.fromBob(await rig.bobSays('hi'));
      await rig.load();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(rig.server.reads, greaterThan(0));
    });

    test('with receipts off the other person is not told, even though the chat is open', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await _off(rig, receipts: false);
      rig.server.fromBob(await rig.bobSays('hi'));
      await rig.load();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(rig.server.reads, 0);
    });

    test('a message with a disappearing timer still has to be marked read, or it would never go', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await _off(rig, receipts: false);
      rig.server.fromBob(await rig.bobSays('this will vanish'), burn: 30);
      await rig.load();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(rig.server.reads, greaterThan(0));
    });

    test('the choice is remembered after restarting the app', () async {
      final store = MemorySecretStore();
      final c1 = ProviderContainer(overrides: [secretStoreProvider.overrideWithValue(store)]);
      await c1.read(chatPrivacyProvider.notifier).setReceipts(false);
      await c1.read(chatPrivacyProvider.notifier).setTyping(false);
      c1.dispose();

      final c2 = ProviderContainer(overrides: [secretStoreProvider.overrideWithValue(store)]);
      addTearDown(c2.dispose);
      c2.read(chatPrivacyProvider);
      await c2.read(chatPrivacyProvider.notifier).ready;
      expect(c2.read(chatPrivacyProvider).receipts, isFalse);
      expect(c2.read(chatPrivacyProvider).typing, isFalse);
    });

    testWidgets('the double tick is hidden when receipts are off', (t) async {
      ChatMessage read() => ChatMessage(id: 'a', fromMe: true, kind: MsgKind.text, createdAt: DateTime(2026), text: 'x', readAt: DateTime(2026));
      await t.pumpWidget(MaterialApp(home: Scaffold(body: MessageBubble(message: read()))));
      expect(find.byIcon(Icons.done_all), findsOneWidget);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: MessageBubble(message: read(), showReadTicks: false))));
      expect(find.byIcon(Icons.done_all), findsNothing);
      expect(find.byIcon(Icons.done), findsOneWidget);
    });
  });

  group('typing indicator', () {
    test('by default typing is shared and theirs is shown', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      rig.ctrl.typing(true);
      expect(rig.rt.typingSent, [true]);
      rig.rt.typ.add({'match_id': conv, 'is_typing': true});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(rig.state.peerTyping, isTrue);
    });

    test('with typing off nothing is sent and theirs is not shown either', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await _off(rig, typing: false);
      await rig.load();
      rig.ctrl.typing(true);
      expect(rig.rt.typingSent, isEmpty);
      rig.rt.typ.add({'match_id': conv, 'is_typing': true});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(rig.state.peerTyping, isFalse);
    });
  });

  testWidgets('the settings screen flips both switches and says they work both ways', (t) async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    await t.pumpWidget(UncontrolledProviderScope(container: rig.container, child: const MaterialApp(home: ChatPrivacyScreen())));
    expect(find.textContaining('both ways'), findsOneWidget);
    await t.tap(find.byKey(const Key('privacy_receipts')));
    await t.pump();
    expect(rig.container.read(chatPrivacyProvider).receipts, isFalse);
    await t.tap(find.byKey(const Key('privacy_typing')));
    await t.pump();
    expect(rig.container.read(chatPrivacyProvider).typing, isFalse);
    await t.tap(find.byKey(const Key('privacy_typing')));
    await t.pump();
    expect(rig.container.read(chatPrivacyProvider).typing, isTrue);
  });
}
