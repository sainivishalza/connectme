import 'dart:typed_data';

import 'package:connectme/core/features.dart';
import 'package:connectme/core/network/api_client.dart';
import 'package:connectme/features/chat/chat_controller.dart';
import 'package:connectme/features/chat/conversation_capabilities.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/voice/voice_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

// What may be sent in a kind of conversation, enforced where messages are made
// and not only where the screen offers them. The server already refuses view once
// outside a one-to-one chat; it cannot see a date invite or a poll, which travel
// encrypted, so for those the app is the only place that can say no.

const _group = (id: conv, group: true);

Future<(Rig, ChatController)> _groupController() async {
  final rig = await Rig.create();
  addTearDown(rig.container.dispose);
  final p = chatControllerProvider(_group);
  rig.container.listen(p, (_, _) {});
  return (rig, rig.container.read(p.notifier));
}

Future<void> _refused(Future<void> Function() send, String message) async {
  Object? caught;
  try {
    await send();
  } catch (e) {
    caught = e;
  }
  expect(caught, isA<ApiException>(), reason: 'the send should be refused with a message the member can read');
  expect((caught as ApiException).message, message);
}

ChatMessage _card(String kind) => ChatMessage(
      id: 'm1',
      fromMe: false,
      kind: MsgKind.card,
      createdAt: DateTime(2026, 1, 1),
      text: 'card',
      card: kind == 'invite' ? {'k': 'invite', 't': 'Dinner', 'at': '2030-01-01T10:00:00Z'} : {'k': 'poll', 'q': 'Where?', 'o': ['A', 'B']},
    );

void main() {
  const viewOnce = 'View once works in one-to-one chats only.';
  const cards = 'Date invites and polls work in one-to-one chats only.';

  group('the policy for each kind of conversation', () {
    test('a one-to-one chat allows view once, cards and has a security code', () {
      const p = SendPolicy.forKind(isGroup: false);
      expect([p.canSendViewOnce, p.canSendCards, p.hasSecurityCode], [true, true, true]);
    });

    test('a group chat allows none of them (decision 248 for the security code)', () {
      const p = SendPolicy.forKind(isGroup: true);
      expect([p.canSendViewOnce, p.canSendCards, p.hasSecurityCode], [false, false, false]);
    });

    test('what the screen is told is what the controller enforces', () {
      for (final group in [false, true]) {
        final caps = ConversationCapabilities.of(null, isGroup: group, features: const Features({}));
        final policy = SendPolicy.forKind(isGroup: group);
        expect([caps.canSendViewOnce, caps.canSendCards, caps.hasSecurityCode], [policy.canSendViewOnce, policy.canSendCards, policy.hasSecurityCode], reason: 'group: $group');
      }
    });
  });

  group('a group chat refuses, and sends and uploads nothing', () {
    test('a view-once photo', () async {
      final (rig, ctrl) = await _groupController();
      await _refused(() => ctrl.sendImage(Uint8List.fromList([1, 2, 3]), viewOnce: true), viewOnce);
      expect(rig.server.uploads, isEmpty);
      expect(rig.server.sends, 0);
    });

    test('a view-once video', () async {
      final (rig, ctrl) = await _groupController();
      await _refused(() => ctrl.sendVideo(Uint8List.fromList([1, 2, 3]), seconds: 3, viewOnce: true), viewOnce);
      expect(rig.server.uploads, isEmpty);
      expect(rig.server.sends, 0);
    });

    test('a voice note opened once', () async {
      final (rig, ctrl) = await _groupController();
      await _refused(() => ctrl.sendVoice(VoiceClip(bytes: Uint8List.fromList([1, 2, 3]), mime: 'audio/aac', seconds: 2), viewOnce: true), viewOnce);
      expect(rig.server.uploads, isEmpty);
      expect(rig.server.sends, 0);
    });

    test('a date invite', () async {
      final (rig, ctrl) = await _groupController();
      await _refused(() => ctrl.sendInvite(title: 'Dinner', at: DateTime.now().add(const Duration(days: 2))), cards);
      expect(rig.server.sends, 0);
    });

    test('a poll', () async {
      final (rig, ctrl) = await _groupController();
      await _refused(() => ctrl.sendPoll('Where?', ['Pizza', 'Sushi']), cards);
      expect(rig.server.sends, 0);
    });

    test('an answer to an invite, and a vote in a poll', () async {
      final (rig, ctrl) = await _groupController();
      await _refused(() => ctrl.answerInvite(_card('invite'), yes: true), cards);
      await _refused(() => ctrl.vote(_card('poll'), 0), cards);
      expect(rig.server.sends, 0);
    });
  });

  group('a group chat still sends what it may', () {
    // The rig has no group keys to encrypt with, so these sends may fail for that
    // reason; what matters is that the policy is not what stops them.
    Future<Object?> outcome(Future<void> Function() send) async {
      try {
        await send();
      } catch (e) {
        return e;
      }
      return null;
    }

    bool refusedByPolicy(Object? e) => e is ApiException && (e.message == viewOnce || e.message == cards);

    test('an ordinary photo, video and voice note are not refused', () async {
      final (_, ctrl) = await _groupController();
      expect(refusedByPolicy(await outcome(() => ctrl.sendImage(Uint8List.fromList([1, 2, 3])))), isFalse);
      expect(refusedByPolicy(await outcome(() => ctrl.sendVideo(Uint8List.fromList([1, 2, 3]), seconds: 2))), isFalse);
      expect(refusedByPolicy(await outcome(() => ctrl.sendVoice(VoiceClip(bytes: Uint8List.fromList([1, 2, 3]), mime: 'audio/aac', seconds: 2)))), isFalse);
    });

    test('plain text is not refused', () async {
      final (_, ctrl) = await _groupController();
      expect(refusedByPolicy(await outcome(() => ctrl.sendText('hello everyone'))), isFalse);
    });
  });

  group('a one-to-one chat is never refused by the policy', () {
    test('view once, an invite and a poll', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      rig.server.fromBob(await rig.bobSays('hello'));
      await rig.load();
      for (final send in <Future<void> Function()>[
        () => rig.ctrl.sendImage(Uint8List.fromList([1, 2, 3]), viewOnce: true),
        () => rig.ctrl.sendInvite(title: 'Dinner', at: DateTime.now().add(const Duration(days: 2))),
        () => rig.ctrl.sendPoll('Where?', ['Pizza', 'Sushi']),
      ]) {
        Object? caught;
        try {
          await send();
        } catch (e) {
          caught = e;
        }
        expect(caught is ApiException && (caught.message == viewOnce || caught.message == cards), isFalse, reason: '$caught');
      }
    });
  });

  group('the safety number', () {
    test('a one-to-one chat has one once there is a session, and a group chat with the same id never does', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      rig.server.fromBob(await rig.bobSays('hello'));
      await rig.load();
      expect(await rig.ctrl.safetyNumber(), isNotNull, reason: 'setup: a session exists for this conversation id');

      final p = chatControllerProvider(_group);
      rig.container.listen(p, (_, _) {});
      expect(await rig.container.read(p.notifier).safetyNumber(), isNull);
    });
  });
}
