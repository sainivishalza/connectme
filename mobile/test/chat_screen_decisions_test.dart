import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The chat screen only renders. What a conversation allows is decided in
/// ConversationCapabilities, so a rule such as "a group chat has no security
/// code" is written once and tested once. This reads the screen's source and
/// fails if a decision about it creeps back in.
///
/// It watches the facts those decisions are made from (is it a group, is the
/// person anonymous, can a Random chat still end, which switches are on, who
/// the other person is). A line that mentions one must be a use of it as data or
/// for display, listed below with how many times it may appear. If you need a new
/// rule, add it to ConversationCapabilities with a row in
/// conversation_capabilities_test.dart, not here.
const _watched = ['isGroup', '.anonymous', 'randomExpiresAt', 'randomKeptByMe', 'peerIsPairing', 'features.allows', 'allows(', 'peerRef'];

/// substring of an allowed line -> how many lines may contain it, and why.
const _allowed = <String, (int, String)>{
  'required this.isGroup': (1, 'the screen is told whether it is a group, by the route'),
  'final bool isGroup;': (1, 'the same field'),
  'group: widget.isGroup);': (1, 'the controller is keyed by conversation and kind'),
  'group: target.isGroup': (1, 'opening another conversation keeps its kind'),
  'group=\${widget.isGroup}': (2, 'route parameters of the starred and gallery screens'),
  'matchId: widget.isGroup ? null : widget.convId': (1, 'the games sheet is told which match, if any'),
  'ConversationCapabilities.of(conv, isGroup: widget.isGroup': (1, 'the one place the screen asks what is allowed'),
  'final peer = widget.isGroup ?': (1, 'the title shown while the conversation loads'),
  'if (widget.isGroup)': (1, 'the group icon instead of a face in the header'),
  'anonymous: conv?.anonymous ?? false': (1, 'the veil on the header face'),
  'conv!.randomExpiresAt!': (1, 'the time the Random countdown counts to'),
  'conv.randomKeptByMe': (1, 'whether I have kept the Random chat'),
  'conv?.peerRef != null': (2, 'the person to give a gift to or block: data the action needs'),
  'conv!.peerRef!': (3, 'the same'),
  'conv?.peerRef == null': (1, 'nothing to report without a person'),
};

void main() {
  test('the chat screen makes no decision about what a conversation allows', () {
    final lines = File('lib/features/chat/screens/chat_screen.dart').readAsLinesSync();
    final used = <String, int>{};
    final strays = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.startsWith('//') || line.startsWith('///')) continue;
      if (!_watched.any(line.contains)) continue;
      final hit = _allowed.keys.where(line.contains).toList();
      if (hit.isEmpty) {
        strays.add('line ${i + 1}: $line');
        continue;
      }
      for (final k in hit) {
        used[k] = (used[k] ?? 0) + 1;
      }
    }
    expect(strays, isEmpty, reason: 'These lines decide something about the conversation. Move the rule into ConversationCapabilities (with a test) and read it here.');
    for (final e in used.entries) {
      expect(e.value, lessThanOrEqualTo(_allowed[e.key]!.$1), reason: '"${e.key}" appears ${e.value} times, at most ${_allowed[e.key]!.$1} are allowed (${_allowed[e.key]!.$2}). A new use is a new decision: put it in ConversationCapabilities.');
    }
  });

  test('every allowed line is still in the screen, so the list cannot go stale', () {
    final text = File('lib/features/chat/screens/chat_screen.dart').readAsStringSync();
    for (final k in _allowed.keys) {
      expect(text.contains(k), isTrue, reason: '"$k" is on the allowed list but no longer in the screen: remove it from the list');
    }
  });
}
