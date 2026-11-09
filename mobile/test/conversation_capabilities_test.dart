import 'package:connectme/core/features.dart';
import 'package:connectme/features/chat/conversation_capabilities.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:flutter_test/flutter_test.dart';

// What a conversation allows, by kind of conversation. The expected values are
// written out by hand from the rules as they stand (and decision 248: a group
// chat has no security code), not worked out by the code under test.

Conversation _conv({bool group = false, bool anonymous = false, String? peerRef = 'ref-1', DateTime? randomEnds}) =>
    Conversation(id: 'c1', title: 'Bob', subtitle: '', isGroup: group, anonymous: anonymous, peerRef: peerRef, randomExpiresAt: randomEnds);

const _allOn = Features({'calls': true, 'games': true});
const _noCalls = Features({'calls': false, 'games': true});
const _noGames = Features({'calls': true, 'games': false});

typedef A = ChatMenuAction;

ConversationCapabilities _of(Conversation? c, {bool group = false, Features features = _allOn}) => ConversationCapabilities.of(c, isGroup: group, features: features);

void main() {
  group('the menu, by kind of conversation (calls and games on)', () {
    test('a chat with someone shown in full', () {
      expect(_of(_conv()).menu, [A.gift, A.verify, A.search, A.starred, A.gallery, A.theme, A.games, A.burn, A.delete, A.unmatch, A.block, A.plan, A.report]);
    });

    test('a chat with an anonymous match adds Reveal at the top', () {
      expect(_of(_conv(anonymous: true)).menu, [A.reveal, A.gift, A.verify, A.search, A.starred, A.gallery, A.theme, A.games, A.burn, A.delete, A.unmatch, A.block, A.plan, A.report]);
    });

    test('a Random pairing has no gift, because its alias names the pairing and not a profile', () {
      final c = _conv(anonymous: true, peerRef: 'pairing:abc', randomEnds: DateTime(2030));
      expect(_of(c).menu, [A.reveal, A.verify, A.search, A.starred, A.gallery, A.theme, A.games, A.burn, A.delete, A.unmatch, A.block, A.plan, A.report]);
    });

    test('a group chat has its own games and no person-to-person actions', () {
      expect(_of(_conv(group: true, peerRef: null), group: true).menu, [A.search, A.starred, A.gallery, A.theme, A.games, A.burn, A.ideas, A.party, A.mlt, A.wyr, A.wingman, A.delete]);
    });

    test('a chat that has not loaded yet offers only what does not need to know who it is with', () {
      expect(_of(null).menu, [A.verify, A.search, A.starred, A.gallery, A.theme, A.games, A.burn, A.delete, A.unmatch, A.plan]);
    });

    test('a chat with nobody to block or report has neither', () {
      final menu = _of(_conv(peerRef: null)).menu;
      expect(menu, isNot(contains(A.block)));
      expect(menu, isNot(contains(A.report)));
      expect(menu, isNot(contains(A.gift)));
      expect(menu, contains(A.unmatch));
    });
  });

  group('the switches', () {
    test('Starred messages belongs to the games switch', () {
      expect(_of(_conv(), features: _noGames).menu, isNot(contains(A.starred)));
      expect(_of(_conv(), features: _allOn).menu, contains(A.starred));
    });

    test('with calls off there are no call buttons, and the menu is unchanged', () {
      expect(_of(_conv(), features: _noCalls).canCall, isFalse);
      expect(_of(_conv(), features: _noCalls).menu, _of(_conv()).menu);
    });

    test('a feature the server did not mention is off', () {
      expect(_of(_conv(), features: const Features({})).canCall, isFalse);
      expect(_of(_conv(), features: const Features({})).menu, isNot(contains(A.starred)));
    });
  });

  group('what may be sent and shown', () {
    test('a one-to-one chat can send view-once media, voice notes opened once, and date or poll cards', () {
      final c = _of(_conv());
      expect(c.canSendViewOnce, isTrue);
      expect(c.canSendCards, isTrue);
    });

    test('a group chat can send neither', () {
      final c = _of(_conv(group: true, peerRef: null), group: true);
      expect(c.canSendViewOnce, isFalse);
      expect(c.canSendCards, isFalse);
    });

    test('calls: one-to-one chats only, and not an anonymous random chat while it can still end', () {
      expect(_of(_conv()).canCall, isTrue);
      expect(_of(_conv(anonymous: true)).canCall, isTrue);
      expect(_of(_conv(anonymous: true, peerRef: 'pairing:a', randomEnds: DateTime(2030))).canCall, isFalse);
      expect(_of(_conv(group: true, peerRef: null), group: true).canCall, isFalse);
      expect(_of(null).canCall, isTrue, reason: 'a direct chat that is still loading shows the buttons, as it always did');
    });

    test('the security code: one-to-one chats have it, group chats do not (decision 248)', () {
      expect(_of(_conv()).hasSecurityCode, isTrue);
      expect(_of(null).hasSecurityCode, isTrue);
      expect(_of(_conv(group: true, peerRef: null), group: true).hasSecurityCode, isFalse);
    });

    test('Truth or Dare opens straight from a link in a one-to-one chat only', () {
      expect(_of(_conv()).opensTruthOrDare, isTrue);
      expect(_of(_conv(group: true, peerRef: null), group: true).opensTruthOrDare, isFalse);
    });

    test('the safety warning on risky messages is for one-to-one chats', () {
      expect(_of(_conv()).showsRiskWarning, isTrue);
      expect(_of(_conv(group: true, peerRef: null), group: true).showsRiskWarning, isFalse);
    });
  });

  group('the banners', () {
    test('the staged reveal (voice step and timer) shows for an anonymous one-to-one chat once it has loaded', () {
      expect(_of(_conv(anonymous: true)).showsStagedReveal, isTrue);
      expect(_of(_conv()).showsStagedReveal, isFalse);
      expect(_of(null).showsStagedReveal, isFalse);
      expect(_of(_conv(group: true, anonymous: true, peerRef: null), group: true).showsStagedReveal, isFalse);
    });

    test('the Random countdown shows while a random chat can still end', () {
      expect(_of(_conv(anonymous: true, peerRef: 'pairing:a', randomEnds: DateTime(2030))).showsRandomCountdown, isTrue);
      expect(_of(_conv()).showsRandomCountdown, isFalse);
      expect(_of(_conv(anonymous: true)).showsRandomCountdown, isFalse, reason: 'an anonymous match is not a Random chat; it does not end');
      expect(_of(null).showsRandomCountdown, isFalse);
    });
  });

  group('rules that hold for every kind of conversation', () {
    final kinds = <String, ConversationCapabilities>{
      'full': _of(_conv()),
      'anonymous': _of(_conv(anonymous: true)),
      'random': _of(_conv(anonymous: true, peerRef: 'pairing:a', randomEnds: DateTime(2030))),
      'group': _of(_conv(group: true, peerRef: null), group: true),
      'anonymous group': _of(_conv(group: true, anonymous: true, peerRef: null), group: true),
      'loading': _of(null),
    };

    test('a group chat never offers a person-to-person action, view-once media, cards, calls or the security code, even if it is flagged anonymous', () {
      for (final name in ['group', 'anonymous group']) {
        final g = kinds[name]!;
        for (final a in [A.reveal, A.gift, A.verify, A.unmatch, A.block, A.plan, A.report]) {
          expect(g.menu, isNot(contains(a)), reason: '$name: $a');
        }
        expect([g.canSendViewOnce, g.canSendCards, g.canCall, g.hasSecurityCode, g.showsRiskWarning, g.showsStagedReveal], everyElement(isFalse), reason: name);
      }
    });

    test('the group-only actions never appear in a one-to-one chat', () {
      for (final e in kinds.entries.where((e) => !e.key.endsWith('group'))) {
        for (final a in [A.ideas, A.party, A.mlt, A.wyr, A.wingman]) {
          expect(e.value.menu, isNot(contains(a)), reason: '${e.key}: $a');
        }
      }
    });

    test('every conversation can be searched, deleted and sent a game, and has a menu with no repeats', () {
      for (final e in kinds.entries) {
        expect(e.value.menu, containsAll([A.search, A.delete, A.games, A.burn, A.gallery, A.theme]), reason: e.key);
        expect(e.value.menu.toSet().length, e.value.menu.length, reason: '${e.key}: an action twice');
      }
    });

    test('the security code and the Verify menu item always go together', () {
      for (final e in kinds.entries) {
        expect(e.value.menu.contains(A.verify), e.value.hasSecurityCode, reason: e.key);
      }
    });
  });
}
