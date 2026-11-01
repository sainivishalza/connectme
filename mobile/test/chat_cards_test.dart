import 'dart:convert';
import 'dart:typed_data';

import 'package:connectme/core/network/api_client.dart';
import 'package:connectme/features/chat/chat_controller.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

Future<MessagePayload> _bobReads(Rig rig, int index) async {
  final w = rig.server.stored[index];
  final plain = await rig.bob.decryptDirect(conv, Uint8List.fromList(base64.decode(w.ciphertext)));
  return MessagePayload.decode(plain)!;
}

Future<void> _bobSends(Rig rig, MessagePayload p, {DateTime? at}) async => rig.server.fromBob(await rig.bobSendsPayload(p), at: at);

/// Reloads from the server so messages Bob "sent" show up.
Future<ChatState> _reload(Rig rig) async {
  await rig.ctrl.refresh();
  return rig.state;
}

void main() {
  group('date invites', () {
    test('an invite is a card inside the encryption, and the other person can answer it', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      final when = DateTime.now().add(const Duration(days: 2));
      await rig.ctrl.sendInvite(title: ' Dinner ', at: when, place: 'Cafe Luna');

      final p = await _bobReads(rig, 0);
      expect(p.card?['k'], 'invite');
      expect(p.card?['t'], 'Dinner');
      expect(p.card?['p'], 'Cafe Luna');
      expect(DateTime.parse(p.card!['at'] as String).difference(when).inSeconds.abs(), lessThan(2));
      expect(rig.server.stored.first.type, 'text', reason: 'the server cannot tell an invite from a text');
      expect(rig.server.stored.first.ciphertext.contains('Dinner'), isFalse);

      final card = rig.state.messages.single;
      expect(card.kind, MsgKind.card);
      // Bob accepts: the card now shows it.
      await _bobSends(rig, MessagePayload.answer(card.id, 'yes'));
      final s = await _reload(rig);
      expect(s.visible(DateTime.now()).single.answers['them'], 'yes');
      expect(s.visible(DateTime.now()), hasLength(1), reason: 'answers are not bubbles');
    });

    test('nobody can answer their own invite, and an invite needs a name and a future time', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await expectLater(rig.ctrl.sendInvite(title: ' ', at: DateTime.now().add(const Duration(days: 1))), throwsA(isA<ApiException>()));
      await expectLater(rig.ctrl.sendInvite(title: 'Walk', at: DateTime.now().subtract(const Duration(hours: 1))), throwsA(isA<ApiException>()));
      expect(rig.server.sends, 0);

      await rig.ctrl.sendInvite(title: 'Walk', at: DateTime.now().add(const Duration(days: 1)));
      final mine = rig.state.messages.single;
      final before = rig.server.sends;
      await rig.ctrl.answerInvite(mine, yes: true);
      expect(rig.server.sends, before, reason: 'answering your own invite sends nothing');
      // A forged answer from the sender's own side is ignored when shown.
      await rig.ctrl.vote(mine, 0); // not a poll: ignored too
      expect(rig.server.sends, before);
    });

    test('an invite from them can be accepted or declined, and the answer is sent encrypted', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      final at = DateTime.now().add(const Duration(days: 1)).toUtc().toIso8601String();
      await _bobSends(rig, MessagePayload.card({'k': 'invite', 't': 'Coffee', 'at': at}, 'Date invite: Coffee'));
      final inv = (await rig.load()).visible(DateTime.now()).single;
      expect(inv.kind, MsgKind.card);
      expect(inv.fromMe, isFalse);
      expect(inv.text, 'Date invite: Coffee');

      await rig.ctrl.answerInvite(inv, yes: true);
      final p = await _bobReads(rig, rig.server.stored.length - 1);
      expect((p.ctl, p.target, p.emoji), ('ans', inv.id, 'yes'));
      expect(rig.state.visible(DateTime.now()).single.answers['me'], 'yes');
      // Changing their mind replaces the answer.
      await rig.ctrl.answerInvite(inv, yes: false);
      expect(rig.state.visible(DateTime.now()).single.answers['me'], 'no');
    });

    test('a card that is neither an invite nor a poll is dropped, not shown half-built', () {
      final bytes = utf8.encode(jsonEncode({'v': 1, 't': 'text', 'b': 'x', 'c': {'k': 'surprise'}}));
      expect(MessagePayload.decode(bytes), isNull);
    });
  });

  group('polls', () {
    test('a poll needs a question and two to four options', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await expectLater(rig.ctrl.sendPoll('', ['a', 'b']), throwsA(isA<ApiException>()));
      await expectLater(rig.ctrl.sendPoll('Where?', ['only one', '  ']), throwsA(isA<ApiException>()));
      await expectLater(rig.ctrl.sendPoll('Where?', ['a', 'b', 'c', 'd', 'e']), throwsA(isA<ApiException>()));
      expect(rig.server.sends, 0);
      await rig.ctrl.sendPoll('Where?', ['Pizza', 'Sushi']);
      final p = await _bobReads(rig, 0);
      expect(p.card?['k'], 'poll');
      expect(p.card?['o'], ['Pizza', 'Sushi']);
    });

    test('each person has one vote; voting again for the same option takes it back', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await rig.ctrl.sendPoll('Where?', ['Pizza', 'Sushi', 'Tacos']);
      final poll = rig.state.messages.single;

      await rig.ctrl.vote(poll, 1);
      expect(rig.state.visible(DateTime.now()).single.answers, {'me': '1'});
      await rig.ctrl.vote(poll, 2); // changes it, still one vote
      expect(rig.state.visible(DateTime.now()).single.answers, {'me': '2'});
      await rig.ctrl.vote(poll, 2); // same again: retract
      expect(rig.state.visible(DateTime.now()).single.answers, isEmpty);
      await rig.ctrl.vote(poll, 7); // no such option
      expect((await _bobReads(rig, rig.server.stored.length - 1)).emoji, '', reason: 'nothing was sent for option 7');

      await _bobSends(rig, MessagePayload.answer(poll.id, '0'));
      final s = await _reload(rig);
      expect(s.visible(DateTime.now()).single.answers, {'them': '0'});
    });
  });

  group('edited messages', () {
    test('my edit reaches the other person encrypted and replaces the text for both', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await rig.ctrl.sendText('see you at 7');
      final m = rig.state.messages.single;
      await rig.ctrl.edit(m, '  see you at 8  ');

      final p = await _bobReads(rig, 1);
      expect((p.ctl, p.target, p.text), ('edit', m.id, 'see you at 8'));
      final shown = rig.state.visible(DateTime.now()).single;
      expect(shown.text, 'see you at 8');
      expect(shown.edited, isTrue);
      // The original is what the server and the cache hold; the notice is applied on top.
      expect(rig.state.messages.firstWhere((x) => x.id == m.id).text, 'see you at 7');
    });

    test('I cannot edit after 15 minutes, other people\'s messages, or to nothing', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      ChatMessage mine(DateTime at, {bool fromMe = true}) => ChatMessage(id: 'x1', fromMe: fromMe, kind: MsgKind.text, createdAt: at, text: 'old');
      await expectLater(rig.ctrl.edit(mine(DateTime.now().subtract(const Duration(minutes: 20))), 'new'), throwsA(isA<ApiException>()));
      await expectLater(rig.ctrl.edit(mine(DateTime.now()), '   '), throwsA(isA<ApiException>()));
      await rig.ctrl.edit(mine(DateTime.now(), fromMe: false), 'new'); // not mine: ignored
      expect(rig.server.sends, 0);
    });

    test('their edit applies only to their own recent text, never to my words or after the window', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      final now = DateTime.now();
      rig.server.fromBob(await rig.bobSays('first draft'), at: now.subtract(const Duration(minutes: 5)));
      rig.server.fromBob(await rig.bobSays('old message'), at: now.subtract(const Duration(hours: 3)));
      await rig.load();
      await rig.ctrl.sendText('my words');
      final ids = rig.state.messages.map((m) => m.id).toList();
      final bobsRecent = rig.state.messages.firstWhere((m) => m.text == 'first draft').id;
      final bobsOld = rig.state.messages.firstWhere((m) => m.text == 'old message').id;
      final mineId = rig.state.messages.firstWhere((m) => m.fromMe).id;
      expect(ids, hasLength(3));

      await _bobSends(rig, MessagePayload.edit(bobsRecent, 'final draft'));
      await _bobSends(rig, MessagePayload.edit(bobsOld, 'rewritten history'));
      await _bobSends(rig, MessagePayload.edit(mineId, 'I never said that'));
      final texts = (await _reload(rig)).visible(DateTime.now()).map((m) => m.text).toList();
      expect(texts, containsAll(['final draft', 'old message', 'my words']));
      expect(texts, isNot(contains('rewritten history')));
      expect(texts, isNot(contains('I never said that')));
    });
  });

  group('pinned messages', () {
    test('a pin is shared, the latest one wins, and unpinning clears it', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await rig.ctrl.sendText('Dinner is at 8, Cafe Luna');
      await rig.ctrl.sendText('something else');
      final a = rig.state.messages[0], b = rig.state.messages[1];
      expect(rig.state.pinned(DateTime.now()), isNull);

      await rig.ctrl.pin(a);
      expect((await _bobReads(rig, 2)).ctl, 'pin');
      expect(rig.state.pinned(DateTime.now())?.id, a.id);
      await rig.ctrl.pin(b);
      expect(rig.state.pinned(DateTime.now())?.id, b.id);

      await _bobSends(rig, MessagePayload.pin(a.id)); // Bob pins another: the newest notice wins
      expect((await _reload(rig)).pinned(DateTime.now())?.id, a.id);

      await rig.ctrl.unpin();
      expect(rig.state.pinned(DateTime.now()), isNull);
    });

    test('a pinned message that was unsent no longer shows a pin', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await rig.ctrl.sendText('pin then regret');
      final m = rig.state.messages.single;
      await rig.ctrl.pin(m);
      expect(rig.state.pinned(DateTime.now()), isNotNull);
      await rig.ctrl.unsend(m);
      expect(rig.state.pinned(DateTime.now()), isNull);
    });
  });

  group('forwarded messages', () {
    test('a forwarded text is marked inside the encryption and shows as forwarded on both sides', () async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await rig.ctrl.sendText('so true', forwarded: true);
      expect((await _bobReads(rig, 0)).forwarded, isTrue);
      expect(rig.state.messages.single.forwarded, isTrue);

      await _bobSends(rig, MessagePayload.text('from elsewhere')..forwarded = true);
      final s = await _reload(rig);
      expect(s.messages.last.forwarded, isTrue);
      // It survives a restart (the cache keeps it).
      rig.container.invalidate(chatControllerProvider((id: conv, group: false)));
      expect((await rig.load()).messages.every((m) => m.forwarded), isTrue);
    });
  });
}
