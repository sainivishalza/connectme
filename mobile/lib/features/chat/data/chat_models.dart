import 'dart:convert';

import '../../../core/models.dart';

/// [control] messages are invisible bookkeeping inside the encrypted chat: an
/// emoji reaction to another message, or a notice that a message was unsent.
enum MsgKind { text, image, voice, video, card, locked, control }

/// A message after decryption (or a placeholder when it cannot be decrypted).
class ChatMessage {
  ChatMessage({
    required this.id,
    required this.fromMe,
    required this.kind,
    required this.createdAt,
    this.text = '',
    this.mediaId,
    this.mediaKey,
    this.mime,
    this.burnAfterS = 0,
    this.readAt,
    this.pending = false,
    this.replyToId,
    this.replyQuote = '',
    this.ctl,
    this.ctlTarget,
    this.emoji = '',
    this.reactions = const {},
    this.viewOnce = false,
    this.openedAt,
    this.card,
    this.edited = false,
    this.forwarded = false,
    this.answers = const {},
  });

  /// For [MsgKind.card]: a date invite ({'k':'invite','t':title,'at':iso,'p':place})
  /// or a poll ({'k':'poll','q':question,'o':[options]}). Lives inside the
  /// encrypted payload like everything else.
  final Map<String, dynamic>? card;

  /// The text was changed after it was sent (worked out from edit notices).
  final bool edited;

  /// Passed on from another conversation.
  final bool forwarded;

  /// Answers to a card by who gave them: {'me': 'yes', 'them': '1'}. For an
  /// invite 'yes' or 'no'; for a poll the chosen option's number.
  final Map<String, String> answers;

  /// A photo, video or voice note that can be opened once by the person it was
  /// sent to. [openedAt] is set once they did (or it expired); after that the
  /// key and the file are gone and only this fact is kept.
  final bool viewOnce;
  final DateTime? openedAt;

  /// Set when this message replies to another: its id and a short quote of it.
  final String? replyToId;
  final String replyQuote;

  /// For [MsgKind.control]: 'react' or 'del', the message it is about, and the emoji.
  final String? ctl;
  final String? ctlTarget;
  final String emoji;

  /// Reactions on this message by who gave them: {'me': emoji, 'them': emoji}.
  /// Worked out from the control messages; never stored.
  final Map<String, String> reactions;

  final String id;
  final bool fromMe;
  final MsgKind kind;
  final DateTime createdAt;
  final String text;
  final String? mediaId;
  final String? mediaKey; // base64 AES-256 key for the attachment
  final String? mime;
  final int burnAfterS;
  final DateTime? readAt;
  final bool pending;

  /// The same message without the means to open its file again.
  ChatMessage withoutMedia() => ChatMessage(
        id: id,
        fromMe: fromMe,
        kind: kind,
        createdAt: createdAt,
        text: text,
        mime: mime,
        burnAfterS: burnAfterS,
        readAt: readAt,
        pending: pending,
        viewOnce: viewOnce,
        openedAt: openedAt,
      );

  /// What is left of a view-once message after it was opened: no file, no key.
  ChatMessage opened(DateTime at) => ChatMessage(
        id: id,
        fromMe: fromMe,
        kind: kind,
        createdAt: createdAt,
        text: text,
        mime: mime,
        readAt: readAt,
        viewOnce: true,
        openedAt: at,
      );

  ChatMessage copyWith({
    DateTime? readAt,
    bool? pending,
    String? id,
    Map<String, String>? reactions,
    String? text,
    bool? edited,
    Map<String, String>? answers,
  }) =>
      ChatMessage(
        viewOnce: viewOnce,
        openedAt: openedAt,
        card: card,
        forwarded: forwarded,
        edited: edited ?? this.edited,
        answers: answers ?? this.answers,
        replyToId: replyToId,
        replyQuote: replyQuote,
        ctl: ctl,
        ctlTarget: ctlTarget,
        emoji: emoji,
        reactions: reactions ?? this.reactions,
        id: id ?? this.id,
        fromMe: fromMe,
        kind: kind,
        createdAt: createdAt,
        text: text ?? this.text,
        mediaId: mediaId,
        mediaKey: mediaKey,
        mime: mime,
        burnAfterS: burnAfterS,
        readAt: readAt ?? this.readAt,
        pending: pending ?? this.pending,
      );
}

/// What goes *inside* the Signal ciphertext. The server never sees this.
class MessagePayload {
  MessagePayload.text(this.text, {this.replyTo, this.quote = ''}) : type = 'text', key = null, mime = null, ctl = null, target = null, emoji = '';
  MessagePayload.media({
    required this.type,
    required this.key,
    required this.mime,
    this.text = '',
  }) : replyTo = null, quote = '', ctl = null, target = null, emoji = '';

  /// An emoji reaction to [target]; an empty [emoji] takes the reaction back.
  MessagePayload.react(this.target, this.emoji)
      : type = 'text', text = '', key = null, mime = null, replyTo = null, quote = '', ctl = 'react';

  /// Tells the other person's app that [target] was unsent.
  MessagePayload.unsend(this.target)
      : type = 'text', text = '', key = null, mime = null, replyTo = null, quote = '', ctl = 'del', emoji = '';

  /// Rich content for a card message (see [ChatMessage.card]); null otherwise.
  Map<String, dynamic>? card;

  /// Set when the sender forwarded this from another conversation.
  bool forwarded = false;

  /// A date invite or a poll. [fallback] is the plain text shown where a card
  /// cannot be (quotes, notifications, search).
  MessagePayload.card(Map<String, dynamic> this.card, String fallback)
      : type = 'text', text = fallback, key = null, mime = null, replyTo = null, quote = '', ctl = null, target = null, emoji = '';

  /// Replaces the text of [target] (the sender's own message) with [newText].
  MessagePayload.edit(this.target, String newText)
      : type = 'text', text = newText, key = null, mime = null, replyTo = null, quote = '', ctl = 'edit', emoji = '';

  /// Pins [target] for both people; [none] clears the pin.
  MessagePayload.pin(this.target)
      : type = 'text', text = '', key = null, mime = null, replyTo = null, quote = '', ctl = 'pin', emoji = '';

  /// Answers a card: 'yes' / 'no' to an invite, an option number to a poll;
  /// an empty [value] takes the answer back.
  MessagePayload.answer(this.target, String value)
      : type = 'text', text = '', key = null, mime = null, replyTo = null, quote = '', ctl = 'ans', emoji = value;

  /// Tells the sender that their view-once message [target] was opened.
  MessagePayload.opened(this.target)
      : type = 'text', text = '', key = null, mime = null, replyTo = null, quote = '', ctl = 'opn', emoji = '';

  /// Clears the pin.
  static const none = '-';

  final String type; // text | image | voice | video
  final String text;
  final String? key;
  final String? mime;
  final String? replyTo; // id of the message this one replies to
  final String quote; // short excerpt of it, so the reply reads on its own
  final String? ctl; // null for real messages, else 'react' | 'del'
  final String? target;
  final String emoji;

  List<int> encode() => utf8.encode(
    jsonEncode({
      'v': 1,
      't': type,
      'b': text,
      if (key != null) 'k': key,
      if (mime != null) 'm': mime,
      if (replyTo != null) 'rt': replyTo,
      if (quote.isNotEmpty) 'rq': quote,
      if (ctl != null) 'ctl': ctl,
      if (target != null) 'tg': target,
      if (emoji.isNotEmpty) 'em': emoji,
      if (card != null) 'c': card,
      if (forwarded) 'fw': true,
    }),
  );

  static MessagePayload? decode(List<int> bytes) {
    try {
      final j = jsonDecode(utf8.decode(bytes)) as Map;
      final t = j['t'] as String;
      final ctl = j['ctl'];
      if (ctl == 'react' && j['tg'] is String) return MessagePayload.react(j['tg'] as String, (j['em'] as String?) ?? '');
      if (ctl == 'del' && j['tg'] is String) return MessagePayload.unsend(j['tg'] as String);
      if (ctl == 'edit' && j['tg'] is String) return MessagePayload.edit(j['tg'] as String, (j['b'] as String?) ?? '');
      if (ctl == 'pin' && j['tg'] is String) return MessagePayload.pin(j['tg'] as String);
      if (ctl == 'opn' && j['tg'] is String) return MessagePayload.opened(j['tg'] as String);
      if (ctl == 'ans' && j['tg'] is String) return MessagePayload.answer(j['tg'] as String, (j['em'] as String?) ?? '');
      if (t == 'text' && j['c'] is Map) {
        final c = Map<String, dynamic>.from(j['c'] as Map);
        if (c['k'] != 'invite' && c['k'] != 'poll') return null;
        return MessagePayload.card(c, (j['b'] as String?) ?? '')..forwarded = j['fw'] == true;
      }
      if (t == 'text') {
        return MessagePayload.text((j['b'] as String?) ?? '', replyTo: j['rt'] as String?, quote: (j['rq'] as String?) ?? '')..forwarded = j['fw'] == true;
      }
      if ((t == 'image' || t == 'voice' || t == 'video') && j['k'] is String) {
        return MessagePayload.media(
          type: t,
          key: j['k'] as String,
          mime: (j['m'] as String?) ?? 'application/octet-stream',
          text: (j['b'] as String?) ?? '',
        )..forwarded = j['fw'] == true;
      }
    } catch (_) {}
    return null;
  }
}

/// A conversation in the list: a 1:1 match or a merged group chat.
class Conversation {
  Conversation({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.isGroup,
    this.anonymous = false,
    this.photoPath,
    this.peerRef,
    this.randomExpiresAt,
    this.randomKeptByMe = false,
    this.voiceStep,
    this.revealTimer,
    this.myOpeningNote = '',
    this.theirOpeningNote = '',
    this.myOpeningAbout = '',
    this.theirOpeningAbout = '',
  });

  /// Notes sent with each side's like, shown at the top of the chat.
  final String myOpeningNote;
  final String theirOpeningNote;

  /// The prompt or photo each like was about ("prompt:1", "photo:0"), or ''.
  final String myOpeningAbout;
  final String theirOpeningAbout;
  final String id;
  final String title;
  final String subtitle;
  final bool isGroup;
  final bool anonymous;
  final String? photoPath;
  final String? peerRef;

  /// True while the partner is known only by a Random pairing's alias, which
  /// names the pairing and not a profile, so it works for report and block only.
  bool get peerIsPairing => peerRef?.startsWith('pairing:') ?? false;

  /// Anonymous random chats end at this time unless both people keep them.
  final DateTime? randomExpiresAt;
  final bool randomKeptByMe;

  /// Voice step of the staged reveal (anonymous matches only).
  final VoiceStepInfo? voiceStep;
  final RevealTimerInfo? revealTimer;
}
