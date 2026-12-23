import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart' show UntrustedIdentityException;

import '../../core/network/api_client.dart';
import 'chat_providers.dart';
import 'data/chat_models.dart';
import 'data/chat_privacy.dart';
import 'data/chat_repository.dart';
import 'data/chat_security.dart';
import 'data/message_cache.dart';
import 'data/realtime_client.dart';
import 'voice/voice_io.dart';
import 'conversation_capabilities.dart';

class ChatState {
  const ChatState({
    this.messages = const [],
    this.peerTyping = false,
    this.burnAfterS = 0,
    this.identityChanged = false,
  });
  final List<ChatMessage> messages;
  final bool peerTyping;
  final int burnAfterS;

  /// The other person's security key is different from the one we trusted.
  /// Nothing is sent or shown from them until it has been reviewed.
  final bool identityChanged;

  ChatState copyWith({
    List<ChatMessage>? messages,
    bool? peerTyping,
    int? burnAfterS,
    bool? identityChanged,
  }) => ChatState(
    messages: messages ?? this.messages,
    peerTyping: peerTyping ?? this.peerTyping,
    burnAfterS: burnAfterS ?? this.burnAfterS,
    identityChanged: identityChanged ?? this.identityChanged,
  );

  /// What the chat shows: messages whose burn timer (counted from when they
  /// were read) has not run out, minus the ones that were unsent, with each
  /// message's reactions attached. Reactions and unsend notices are control
  /// messages in the same encrypted stream; they are applied here, in order,
  /// and never shown as bubbles. A notice only counts when it comes from the
  /// message's own sender, so nobody can make the other person's words vanish.
  List<ChatMessage> visible(DateTime now) {
    final byId = {for (final m in messages) m.id: m};
    final gone = <String>{};
    final reacts = <String, Map<String, String>>{};
    final answers = <String, Map<String, String>>{};
    final edits = <String, ChatMessage>{};
    final openedAt = <String, DateTime>{};
    for (final c in messages) {
      if (c.kind != MsgKind.control || c.ctlTarget == null) continue;
      final target = byId[c.ctlTarget];
      if (c.ctl == 'del') {
        if (target != null && target.fromMe == c.fromMe) gone.add(target.id);
      } else if (c.ctl == 'react' && target != null) {
        final who = reacts.putIfAbsent(target.id, () => {});
        c.emoji.isEmpty ? who.remove(c.fromMe ? 'me' : 'them') : who[c.fromMe ? 'me' : 'them'] = c.emoji;
      } else if (c.ctl == 'opn' && target != null) {
        // Only the person it was sent to can say they opened it; it is shown on my own message.
        if (target.fromMe && !c.fromMe && target.viewOnce) openedAt[target.id] = c.createdAt;
      } else if (c.ctl == 'edit' && target != null) {
        // Only the sender can change their own words, and only for a while.
        if (target.fromMe == c.fromMe && target.kind == MsgKind.text && !c.createdAt.isAfter(target.createdAt.add(editWindow + const Duration(minutes: 1)))) {
          edits[target.id] = c;
        }
      } else if (c.ctl == 'ans' && target != null && target.kind == MsgKind.card) {
        // Nobody answers their own invite; a poll takes a vote from each person.
        if (target.card?['k'] == 'invite' && target.fromMe == c.fromMe) continue;
        final who = answers.putIfAbsent(target.id, () => {});
        c.emoji.isEmpty ? who.remove(c.fromMe ? 'me' : 'them') : who[c.fromMe ? 'me' : 'them'] = c.emoji;
      }
    }
    return [
      for (final m in messages)
        if (m.kind != MsgKind.control &&
            !gone.contains(m.id) &&
            !(m.burnAfterS > 0 && m.readAt != null && now.isAfter(m.readAt!.add(Duration(seconds: m.burnAfterS)))))
          (openedAt.containsKey(m.id) && m.openedAt == null ? m.opened(openedAt[m.id]!) : m).copyWith(
            reactions: reacts[m.id],
            answers: answers[m.id],
            text: edits[m.id]?.text,
            edited: edits.containsKey(m.id) ? true : null,
          ),
    ];
  }

  /// How long after sending a message can still be edited.
  static const editWindow = Duration(minutes: 15);

  /// The message pinned for both people, or null. The latest pin notice wins;
  /// a pin on a message that was unsent shows nothing.
  ChatMessage? pinned(DateTime now) {
    String? id;
    for (final c in messages) {
      if (c.kind == MsgKind.control && c.ctl == 'pin' && c.ctlTarget != null) {
        id = c.ctlTarget == MessagePayload.none ? null : c.ctlTarget;
      }
    }
    if (id == null) return null;
    return visible(now).where((m) => m.id == id).firstOrNull;
  }
}

/// Family key: conversation id + whether it is a merged group chat.
typedef ConvKey = ({String id, bool group});

final chatControllerProvider = AsyncNotifierProvider.autoDispose
    .family<ChatController, ChatState, ConvKey>(ChatController.new);

class ChatController extends AsyncNotifier<ChatState> {
  ChatController(this.key);
  final ConvKey key;

  String get _id => key.id;
  ChatSecurity get _sec => ref.read(chatSecurityProvider)!;
  MessageCache get _cache => ref.read(messageCacheProvider)!;

  /// Saves the conversation on this device, and lets the chat list know: a chat
  /// counts as started once the device holds a message of it.
  Future<void> _saveCache(String id, Map<String, ChatMessage> messages) async {
    await _cache.save(id, messages);
    ref.invalidate(startedChatsProvider);
  }
  ChatRepository get _repo => ref.read(chatRepositoryProvider);
  RealtimeClient? get _rt => ref.read(realtimeProvider);

  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _typingOff;
  bool _identityChanged = false;

  @override
  Future<ChatState> build() async {
    // Captured now: Ref must not be used inside dispose callbacks.
    final rt = ref.read(realtimeProvider);
    ref.onDispose(() {
      for (final s in _subs) {
        s.cancel();
      }
      _typingOff?.cancel();
      rt?.leave(_id);
    });
    await ref.read(chatPrivacyProvider.notifier).ready;
    await _sec.ensureReady();
    if (key.group) {
      try {
        await _sec.prepareGroup(_id);
      } catch (_) {
        // Keys may not all be published yet; retried on refresh.
      }
    }
    final msgs = await _loadAll();
    await _noteChangedMembers();

    if (rt != null) {
      unawaited(rt.join(_id));
      _subs.addAll([
        rt.messages.listen((e) => _inTurn(() => _onIncoming(e))),
        rt.signals.listen((t) {
          if (t == 'match:$_id') _inTurn(_catchUp);
        }),
        rt.typing.listen((e) {
          // Two-way: if I do not share when I type, I do not see theirs either.
          if (e['match_id'] == _id && ref.read(chatPrivacyProvider).typing) _setTyping(e['is_typing'] == true);
        }),
        rt.receipts.listen((e) {
          if (e['match_id'] == _id) _markMineRead(DateTime.now());
        }),
      ]);
    }
    unawaited(_markRead(msgs));
    return ChatState(messages: msgs, identityChanged: _identityChanged);
  }

  // --- loading ---------------------------------------------------------

  Future<List<ChatMessage>> _loadAll() async {
    final wire = await _repo.messages(_id);
    final cached = await _cache.load(_id);
    final out = <ChatMessage>[];
    final keep = <String, ChatMessage>{};
    for (final w in wire) {
      var m = cached[w.id];
      if (w.viewOnce && w.openedAt != null) {
        // Opened (or expired): the server kept no file and no key, and neither do we.
        m = (m ?? _tombstone(w)).opened(w.openedAt!);
      }
      m ??= await _decrypt(w);
      if (m.kind != MsgKind.locked) {
        keep[w.id] = m; // only successes are cached (locked ones may be retried)
      }
      out.add(w.readAt != null ? m.copyWith(readAt: w.readAt) : m);
    }
    // Drop cached messages that are gone from the server (burned/deleted),
    // but only inside the window this page covers.
    final oldest = wire.isEmpty ? null : wire.first.id;
    for (final e in cached.entries) {
      if (!keep.containsKey(e.key) &&
          oldest != null &&
          e.key.compareTo(oldest) < 0) {
        keep[e.key] = e.value;
      }
    }
    await _saveCache(_id, keep);
    return out;
  }

  static MsgKind _kindOf(String type) => switch (type) {
        'image' => MsgKind.image,
        'voice' => MsgKind.voice,
        'video' => MsgKind.video,
        _ => MsgKind.text,
      };

  ChatMessage _tombstone(WireMessage w) => ChatMessage(
        id: w.id,
        fromMe: w.fromMe,
        kind: _kindOf(w.type),
        createdAt: w.createdAt,
        viewOnce: true,
        openedAt: w.openedAt,
      );

  /// A group member's new identity is noticed while collecting keys, not while
  /// decrypting, so it is read back from there.
  Future<void> _noteChangedMembers() async {
    if (key.group) _identityChanged = (await _sec.changedMembers(_id)).isNotEmpty;
  }

  /// A member can post their key after this chat was opened, so a message that
  /// will not decrypt is tried once more after collecting new keys.
  Future<Uint8List> _decryptFromGroup(WireMessage w) async {
    try {
      return await _sec.decryptGroup(_id, w.senderToken, w.ciphertext);
    } catch (_) {
      await _sec.prepareGroup(_id);
      return _sec.decryptGroup(_id, w.senderToken, w.ciphertext);
    }
  }

  Future<ChatMessage> _decrypt(WireMessage w) async {
    ChatMessage locked(String why) => ChatMessage(
      id: w.id,
      fromMe: w.fromMe,
      kind: MsgKind.locked,
      text: why,
      createdAt: w.createdAt,
      burnAfterS: w.burnAfterS,
    );
    if (w.fromMe) return locked('Sent from another device');
    try {
      final Uint8List bytes = key.group
          ? await _decryptFromGroup(w)
          : await _sec.decryptDirect(_id, w.ciphertext);
      final p = MessagePayload.decode(bytes);
      if (p == null) return locked('Unsupported message');
      if (p.ctl != null) {
        return ChatMessage(
          id: w.id,
          fromMe: false,
          kind: MsgKind.control,
          ctl: p.ctl,
          ctlTarget: p.target,
          emoji: p.emoji,
          text: p.text,
          burnAfterS: 0,
          createdAt: w.createdAt,
          readAt: w.readAt,
        );
      }
      return ChatMessage(
        replyToId: p.replyTo,
        replyQuote: p.quote,
        id: w.id,
        fromMe: false,
        kind: p.card != null ? MsgKind.card : _kindOf(p.type),
        card: p.card,
        forwarded: p.forwarded,
        viewOnce: w.viewOnce,
        openedAt: w.openedAt,
        text: p.text,
        mediaId: w.mediaId,
        mediaKey: p.key,
        mime: p.mime,
        burnAfterS: w.burnAfterS,
        createdAt: w.createdAt,
        readAt: w.readAt,
      );
    } on UntrustedIdentityException {
      _identityChanged = true;
      return locked('Their security key changed. Review it under Verify security.');
    } catch (_) {
      return locked("Couldn't decrypt this message");
    }
  }

  /// Reload from the server (pull-to-refresh), re-fetching group keys first.
  Future<void> refresh() async {
    if (key.group) {
      try {
        await _sec.prepareGroup(_id);
      } catch (_) {}
    }
    final msgs = await _loadAll();
    await _noteChangedMembers();
    state = AsyncData(
      (state.value ?? const ChatState()).copyWith(messages: msgs, identityChanged: _identityChanged),
    );
  }

  // --- realtime --------------------------------------------------------

  Future<void> _turn = Future.value();

  /// Live messages and catch-ups run one at a time: a message's key works once,
  /// so the same message must never be decrypted twice.
  void _inTurn(Future<void> Function() work) {
    _turn = _turn.then((_) => work()).catchError((_) {});
  }

  /// Fetches what was sent while the connection was down and adds it.
  Future<void> _catchUp() async {
    final fetched = await _loadAll();
    await _noteChangedMembers();
    final cur = state.value;
    if (cur == null) return;
    final have = {for (final m in cur.messages) m.id};
    final readAt = {for (final m in fetched) m.id: m.readAt};
    final added = [for (final m in fetched) if (!have.contains(m.id)) m];
    state = AsyncData(
      cur.copyWith(
        messages: [
          for (final m in cur.messages)
            m.readAt == null && readAt[m.id] != null ? m.copyWith(readAt: readAt[m.id]) : m,
          ...added,
        ],
        identityChanged: _identityChanged,
      ),
    );
    if (added.any((m) => !m.fromMe)) unawaited(_markRead());
  }

  Future<void> _onIncoming(Map<String, dynamic> e) async {
    if (e['match_id'] != _id) return;
    final w = WireMessage.fromJson(e);
    final cur = state.value;
    if (cur == null || cur.messages.any((m) => m.id == w.id)) return;
    final m = await _decrypt(w);
    await _noteChangedMembers();
    if (m.kind != MsgKind.locked) {
      final c = await _cache.load(_id);
      c[w.id] = m;
      await _saveCache(_id, c);
    }
    state = AsyncData(
      cur.copyWith(
        messages: [...(state.value ?? cur).messages, m],
        peerTyping: false,
        identityChanged: _identityChanged,
      ),
    );
    if (!w.fromMe) unawaited(_markRead());
  }

  void _setTyping(bool v) {
    final cur = state.value;
    if (cur == null) return;
    _typingOff?.cancel();
    state = AsyncData(cur.copyWith(peerTyping: v));
    if (v) {
      _typingOff = Timer(const Duration(seconds: 6), () => _setTyping(false));
    }
  }

  void _markMineRead(DateTime at) {
    final cur = state.value;
    if (cur == null) return;
    state = AsyncData(
      cur.copyWith(
        messages: [
          for (final m in cur.messages)
            m.fromMe && m.readAt == null ? m.copyWith(readAt: at) : m,
        ],
      ),
    );
  }

  /// Remembers on this phone what has been shown, for the chat list's unread
  /// marks. It happens whatever the read-receipt setting: nothing is sent.
  Future<void> _markSeen(List<ChatMessage> msgs) async {
    final seen = ref.read(chatSeenProvider);
    String? newest;
    for (final m in msgs) {
      if (!m.fromMe && (newest == null || m.id.compareTo(newest) > 0)) newest = m.id;
    }
    if (seen == null || newest == null) return;
    await seen.mark(_id, newest);
    if (ref.mounted) ref.invalidate(chatNewsProvider);
  }

  Future<void> _markRead([List<ChatMessage>? msgs]) async {
    try {
      await _markSeen(msgs ?? state.value?.messages ?? const []);
      if (!ref.mounted) return;
      if (!ref.read(chatPrivacyProvider).receipts) {
        // Receipts are off. The one exception: a disappearing timer starts when a
        // message is read, so those still have to be marked or they would never go.
        final unreadTimed = (msgs ?? state.value?.messages)?.any((m) => !m.fromMe && m.readAt == null && m.burnAfterS > 0) ?? false;
        if (!unreadTimed) return;
      }
      final rt = _rt;
      if (rt != null && rt.connected && await rt.readReceipt(_id)) return;
      await _repo.markRead(_id);
    } catch (_) {
      // Non-critical.
    }
  }

  void typing(bool v) {
    if (!ref.read(chatPrivacyProvider).typing) return;
    _rt?.setTyping(_id, v);
  }

  void setBurn(int seconds) {
    final cur = state.value;
    if (cur != null) state = AsyncData(cur.copyWith(burnAfterS: seconds));
  }

  // --- sending ---------------------------------------------------------

  /// Refuses to send while the other person's security key is unreviewed:
  /// anything sent now would go to a key we no longer trust.
  late final SendPolicy _policy = SendPolicy.forKind(isGroup: key.group);

  /// Refuses before anything is encrypted or uploaded. The screen does not offer
  /// view once in a group; this makes it true however a send is started.
  void _requireViewOnceAllowed(bool viewOnce) {
    if (viewOnce && !_policy.canSendViewOnce) throw ApiException(0, 'View once works in one-to-one chats only.');
  }

  /// The same for date invites, polls and the answers to them.
  void _requireCardsAllowed() {
    if (!_policy.canSendCards) throw ApiException(0, 'Date invites and polls work in one-to-one chats only.');
  }

  void _requireTrustedKey() {
    if (_identityChanged && _policy.blocksSendOnKeyChange) {
      throw ApiException(409, 'Review their new security key first (menu > Verify security).');
    }
  }

  /// The safety number for this chat (one-to-one only), or null if there is
  /// no session yet.
  Future<String?> safetyNumber() async => _policy.hasSecurityCode ? _sec.safetyNumber(_id) : null;

  /// Accepts the other person's new key after review, then reloads.
  Future<void> trustNewKey() async {
    if (key.group) {
      await _sec.trustChangedMembers(_id);
    } else {
      await _sec.trustNewIdentity(_id);
    }
    _identityChanged = false;
    final cur = state.value ?? const ChatState();
    state = AsyncData(cur.copyWith(identityChanged: false));
    await refresh();
  }

  /// [replyTo] makes this a reply: it carries the other message's id and a
  /// short quote of it, inside the encrypted payload.
  Future<void> sendText(String text, {ChatMessage? replyTo, bool forwarded = false}) async {
    final t = text.trim();
    if (t.isEmpty) return;
    _requireTrustedKey();
    final quote = replyTo == null || replyTo.id.startsWith('tmp-') ? null : excerpt(replyTo);
    await _send(
      MessagePayload.text(t.length > 4000 ? t.substring(0, 4000) : t, replyTo: quote == null ? null : replyTo!.id, quote: quote ?? '')..forwarded = forwarded,
      'text',
      null,
    );
  }

  /// A short, plain description of a message for the quote in a reply.
  static String excerpt(ChatMessage m) {
    switch (m.kind) {
      case MsgKind.image:
        return 'Photo';
      case MsgKind.voice:
        return 'Voice note';
      case MsgKind.video:
        return 'Video';
      case MsgKind.card:
        return m.text;
      case MsgKind.text:
        final t = m.text.replaceAll('\n', ' ').trim();
        return t.length > 80 ? '${t.substring(0, 80)}…' : t;
      default:
        return '';
    }
  }

  /// Reacts to [m] with [emoji]; reacting with the same emoji again takes it back.
  Future<void> react(ChatMessage m, String emoji) async {
    if (m.id.startsWith('tmp-') || m.kind == MsgKind.control) return;
    _requireTrustedKey();
    final mine = state.value?.visible(DateTime.now()).where((x) => x.id == m.id).firstOrNull?.reactions['me'];
    await _send(MessagePayload.react(m.id, mine == emoji ? '' : emoji), 'text', null);
  }

  /// Unsends one of my own messages for everyone: it is deleted on the server,
  /// then the other person's app is told so it disappears there right away.
  Future<void> unsend(ChatMessage m) async {
    if (!m.fromMe || m.pending || m.id.startsWith('tmp-') || m.kind == MsgKind.control) return;
    await _repo.unsendMessage(_id, m.id);
    final cur = state.value;
    if (cur != null) state = AsyncData(cur.copyWith(messages: cur.messages.where((x) => x.id != m.id).toList()));
    final c = await _cache.load(_id);
    c.remove(m.id);
    await _saveCache(_id, c);
    try {
      await _send(MessagePayload.unsend(m.id), 'text', null);
    } catch (_) {
      // The notice is only a courtesy; the server copy is already gone.
    }
  }

  // --- cards, edits and pins -------------------------------------------

  /// Proposes a date: a card the other person can accept or decline.
  Future<void> sendInvite({required String title, required DateTime at, String place = ''}) async {
    _requireCardsAllowed();
    final t = title.trim();
    if (t.isEmpty) throw ApiException(0, 'Give the date a name, like "Dinner".');
    if (!at.isAfter(DateTime.now())) throw ApiException(0, 'Pick a time in the future.');
    _requireTrustedKey();
    final p = place.trim();
    await _send(
      MessagePayload.card({'k': 'invite', 't': t, 'at': at.toUtc().toIso8601String(), if (p.isNotEmpty) 'p': p}, 'Date invite: $t'),
      'text',
      null,
    );
  }

  /// Accepts or declines an invite from the other person.
  Future<void> answerInvite(ChatMessage m, {required bool yes}) async {
    _requireCardsAllowed();
    if (m.fromMe || m.kind != MsgKind.card || m.card?['k'] != 'invite' || m.id.startsWith('tmp-')) return;
    _requireTrustedKey();
    await _send(MessagePayload.answer(m.id, yes ? 'yes' : 'no'), 'text', null);
  }

  /// A quick poll with two to four options; each person gets one vote.
  Future<void> sendPoll(String question, List<String> options) async {
    _requireCardsAllowed();
    final q = question.trim();
    final o = [for (final x in options) if (x.trim().isNotEmpty) x.trim()];
    if (q.isEmpty) throw ApiException(0, 'Ask a question first.');
    if (o.length < 2 || o.length > 4) throw ApiException(0, 'A poll needs two to four options.');
    _requireTrustedKey();
    await _send(MessagePayload.card({'k': 'poll', 'q': q, 'o': o}, 'Poll: $q'), 'text', null);
  }

  /// Votes for option [index]; voting for the same option again takes it back.
  Future<void> vote(ChatMessage m, int index) async {
    _requireCardsAllowed();
    final opts = m.card?['o'];
    if (m.kind != MsgKind.card || m.card?['k'] != 'poll' || opts is! List || index < 0 || index >= opts.length || m.id.startsWith('tmp-')) return;
    _requireTrustedKey();
    final mine = state.value?.visible(DateTime.now()).where((x) => x.id == m.id).firstOrNull?.answers['me'];
    await _send(MessagePayload.answer(m.id, mine == '$index' ? '' : '$index'), 'text', null);
  }

  /// Changes the text of one of my own messages, for both of us. Allowed for
  /// [ChatState.editWindow] after sending; the other person's app enforces the
  /// same limit, so a late notice is ignored there.
  Future<void> edit(ChatMessage m, String newText) async {
    final t = newText.trim();
    if (!m.fromMe || m.kind != MsgKind.text || m.pending || m.id.startsWith('tmp-')) return;
    if (t.isEmpty) throw ApiException(0, 'A message cannot be empty. Unsend it instead.');
    if (DateTime.now().difference(m.createdAt) > ChatState.editWindow) {
      throw ApiException(0, 'You can edit a message for 15 minutes after sending it.');
    }
    _requireTrustedKey();
    await _send(MessagePayload.edit(m.id, t.length > 4000 ? t.substring(0, 4000) : t), 'text', null);
  }

  /// Pins [m] at the top of the chat for both of you (one pin at a time).
  Future<void> pin(ChatMessage m) async {
    if (m.id.startsWith('tmp-') || m.kind == MsgKind.control || m.kind == MsgKind.locked) return;
    _requireTrustedKey();
    await _send(MessagePayload.pin(m.id), 'text', null);
  }

  Future<void> unpin() async {
    _requireTrustedKey();
    await _send(MessagePayload.pin(MessagePayload.none), 'text', null);
  }

  /// [viewOnce]: the other person can open it once; it is then gone.
  Future<void> sendImage(Uint8List bytes, {String mime = 'image/jpeg', bool viewOnce = false, bool forwarded = false}) async {
    _requireViewOnceAllowed(viewOnce);
    _requireTrustedKey();
    final enc = await ChatSecurity.encryptAttachment(bytes);
    final mediaId = await _repo.uploadMedia(_id, enc.blob);
    await _send(
      MessagePayload.media(type: 'image', key: enc.key, mime: mime)..forwarded = forwarded,
      'image',
      mediaId,
      viewOnce: viewOnce,
    );
  }

  /// Sends a short clip, encrypted like every attachment. The length in whole
  /// seconds travels inside the encrypted payload.
  Future<void> sendVideo(Uint8List bytes, {required int seconds, String mime = 'video/mp4', bool viewOnce = false}) async {
    _requireViewOnceAllowed(viewOnce);
    _requireTrustedKey();
    final enc = await ChatSecurity.encryptAttachment(bytes);
    final mediaId = await _repo.uploadMedia(_id, enc.blob, video: true);
    await _send(
      MessagePayload.media(type: 'video', key: enc.key, mime: mime, text: '$seconds'),
      'video',
      mediaId,
      viewOnce: viewOnce,
    );
  }

  /// Encrypts a recorded clip like any attachment and sends it as a voice
  /// note; the duration travels inside the encrypted payload.
  Future<void> sendVoice(VoiceClip clip, {bool viewOnce = false}) async {
    _requireViewOnceAllowed(viewOnce);
    _requireTrustedKey();
    final enc = await ChatSecurity.encryptAttachment(clip.bytes);
    final mediaId = await _repo.uploadMedia(_id, enc.blob);
    await _send(
      MessagePayload.media(
        type: 'voice',
        key: enc.key,
        mime: clip.mime,
        text: '${clip.seconds}',
      ),
      'voice',
      mediaId,
      viewOnce: viewOnce,
    );
  }

  /// Encrypts for this chat, and says in plain words why it could not.
  Future<String> _encrypt(MessagePayload p) async {
    try {
      return key.group ? await _sec.encryptGroup(_id, p.encode()) : await _sec.encryptDirect(_id, p.encode());
    } on UntrustedIdentityException {
      rethrow;
    } on ApiException catch (e) {
      // The other person has never opened the app, so they have no key to encrypt to.
      if (e.status == 404) {
        throw ApiException(409, "They haven't opened ConnectMe yet, so this chat can't be encrypted. Try again once they have.");
      }
      rethrow;
    } catch (e, st) {
      debugPrint('chat: could not encrypt (${e.runtimeType}): $e $st');
      throw ApiException(0, "This message couldn't be encrypted. Close the chat and open it again.");
    }
  }

  Future<void> _send(MessagePayload p, String type, String? mediaId, {bool viewOnce = false}) async {
    final cur = state.value ?? const ChatState();
    // A view-once message already disappears; a timer on top would only confuse.
    final burn = viewOnce ? 0 : cur.burnAfterS;
    final tmpId = 'tmp-${DateTime.now().microsecondsSinceEpoch}';
    final pending = ChatMessage(
      id: tmpId,
      fromMe: true,
      kind: p.ctl != null ? MsgKind.control : (p.card != null ? MsgKind.card : _kindOf(type)),
      card: p.card,
      forwarded: p.forwarded,
      viewOnce: viewOnce,
      text: p.text,
      mediaId: mediaId,
      mediaKey: p.key,
      mime: p.mime,
      burnAfterS: p.ctl != null ? 0 : burn,
      createdAt: DateTime.now(),
      pending: true,
      replyToId: p.replyTo,
      replyQuote: p.quote,
      ctl: p.ctl,
      ctlTarget: p.target,
      emoji: p.emoji,
    );
    state = AsyncData(cur.copyWith(messages: [...cur.messages, pending]));

    try {
      final ct = await _encrypt(p);
      final body = {
        'type': type,
        'ciphertext': ct,
        'media_id': ?mediaId,
        'burn_after_s': burn,
        if (viewOnce) 'view_once': true,
      };
      final viaSocket = await _rt?.sendMessage(_id, body);
      final stored = viaSocket != null
          ? WireMessage.fromJson(viaSocket)
          : await _repo.send(
              _id,
              type: type,
              ciphertextB64: ct,
              mediaId: mediaId,
              burnAfterS: burn,
              viewOnce: viewOnce,
            );

      if (viewOnce && !stored.viewOnce) {
        // An older server or relay dropped the flag: this went out as a normal
        // photo. Take it back rather than let the sender believe it will vanish.
        try {
          await _repo.unsendMessage(_id, stored.id);
        } catch (_) {}
        throw ApiException(409, "Couldn't send as view once. Update the app or try again later.");
      }
      // The sender keeps no way to open their own view-once file again.
      final sent = viewOnce
          ? pending.copyWith(id: stored.id, pending: false).withoutMedia()
          : pending.copyWith(id: stored.id, pending: false);
      final c = await _cache.load(_id);
      c[stored.id] = sent;
      await _saveCache(_id, c);
      final now = state.value ?? cur;
      // A socket echo may already have added it; keep exactly one copy.
      final without = now.messages
          .where((m) => m.id != tmpId && m.id != stored.id)
          .toList();
      state = AsyncData(now.copyWith(messages: [...without, sent]));
    } catch (e) {
      debugPrint('chat: send failed (${e.runtimeType}): $e');
      final now = state.value ?? cur;
      state = AsyncData(
        now.copyWith(
          messages: now.messages.where((m) => m.id != tmpId).toList(),
        ),
      );
      rethrow;
    }
  }

  /// Decrypts an attachment for display.
  Future<Uint8List> openAttachment(ChatMessage m) async {
    if (m.mediaId == null || m.mediaKey == null) {
      throw ApiException(0, 'Attachment unavailable');
    }
    final blob = await _repo.downloadMedia(m.mediaId!);
    return ChatSecurity.decryptAttachment(blob, m.mediaKey!);
  }

  /// Opens a view-once photo, video or voice note for the one time allowed.
  /// It is marked opened (and the key dropped) as soon as it is decrypted, so
  /// even if the app is closed while looking, it cannot be opened again.
  Future<Uint8List> openViewOnce(ChatMessage m) async {
    if (!m.viewOnce || m.fromMe || m.openedAt != null) throw ApiException(404, 'Already opened');
    if (m.mediaId == null || m.mediaKey == null) throw ApiException(404, 'Already opened');
    final Uint8List bytes;
    try {
      bytes = await ChatSecurity.decryptAttachment(await _repo.downloadMedia(m.mediaId!), m.mediaKey!);
    } on ApiException catch (e) {
      if (e.status == 404) await _markOpened(m.id);
      rethrow;
    }
    await _markOpened(m.id);
    unawaited(_tellOpened(m.id));
    return bytes;
  }

  /// Lets the sender's app show "Opened" at once. Best effort: the server's own
  /// record (and a refresh) shows it anyway.
  Future<void> _tellOpened(String id) async {
    try {
      if (!_identityChanged) await _send(MessagePayload.opened(id), 'text', null);
    } catch (_) {}
  }

  Future<void> _markOpened(String id) async {
    final now = DateTime.now();
    final cur = state.value;
    if (cur != null) {
      state = AsyncData(cur.copyWith(messages: [
        for (final x in cur.messages) x.id == id ? x.opened(now) : x,
      ]));
    }
    final c = await _cache.load(_id);
    final m = c[id];
    if (m != null) {
      c[id] = m.opened(now);
      await _saveCache(_id, c);
    }
  }

  Future<void> deleteConversation() async {
    await _repo.deleteConversation(_id);
    await _cache.clear(_id);
  }
}
