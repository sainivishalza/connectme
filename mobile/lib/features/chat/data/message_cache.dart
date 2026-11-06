import 'dart:convert';

import '../crypto/secret_store.dart';
import 'chat_models.dart';

/// On-device cache of decrypted messages.
///
/// A Signal message key is used once, so a ciphertext can be decrypted only
/// once. Both received messages (after first decryption) and sent messages
/// (which are encrypted for the recipient, not for us) must therefore be kept
/// locally in plaintext form. Stored in the platform keystore.
class MessageCache {
  MessageCache(this._s, this.ns);
  final SecretStore _s;
  final String ns;

  String _k(String conv) => 'chat.$ns.$conv';

  Future<Map<String, ChatMessage>> load(String conv) async {
    final raw = await _s.read(_k(conv));
    if (raw == null) return {};
    final out = <String, ChatMessage>{};
    try {
      for (final e in (jsonDecode(raw) as Map).entries) {
        out[e.key as String] = _from(
          e.key as String,
          Map<String, dynamic>.from(e.value as Map),
        );
      }
    } catch (_) {
      return {};
    }
    return out;
  }

  Future<void> save(String conv, Map<String, ChatMessage> messages) async {
    await _s.write(
      _k(conv),
      jsonEncode({for (final e in messages.entries) e.key: _to(e.value)}),
    );
  }

  Future<void> clear(String conv) => _s.delete(_k(conv));

  /// Whether this device holds any message of the conversation.
  Future<bool> has(String conv) async {
    final raw = await _s.read(_k(conv));
    return raw != null && raw != '{}';
  }

  Map<String, dynamic> _to(ChatMessage m) => {
    'me': m.fromMe,
    'k': m.kind.name,
    't': m.text,
    'mid': m.mediaId,
    'mk': m.mediaKey,
    'mime': m.mime,
    'b': m.burnAfterS,
    'at': m.createdAt.toIso8601String(),
    if (m.replyToId != null) 'rt': m.replyToId,
    if (m.replyQuote.isNotEmpty) 'rq': m.replyQuote,
    if (m.ctl != null) 'ctl': m.ctl,
    if (m.ctlTarget != null) 'tg': m.ctlTarget,
    if (m.emoji.isNotEmpty) 'em': m.emoji,
    if (m.card != null) 'cd': m.card,
    if (m.forwarded) 'fw': true,
    if (m.viewOnce) 'vo': true,
    if (m.openedAt != null) 'op': m.openedAt!.toIso8601String(),
  };

  ChatMessage _from(String id, Map<String, dynamic> j) => ChatMessage(
    id: id,
    fromMe: j['me'] == true,
    kind: MsgKind.values.firstWhere(
      (k) => k.name == j['k'],
      orElse: () => MsgKind.locked,
    ),
    text: j['t'] as String? ?? '',
    mediaId: j['mid'] as String?,
    mediaKey: j['mk'] as String?,
    mime: j['mime'] as String?,
    burnAfterS: (j['b'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
    replyToId: j['rt'] as String?,
    replyQuote: j['rq'] as String? ?? '',
    ctl: j['ctl'] as String?,
    ctlTarget: j['tg'] as String?,
    emoji: j['em'] as String? ?? '',
    card: j['cd'] is Map ? Map<String, dynamic>.from(j['cd'] as Map) : null,
    forwarded: j['fw'] == true,
    viewOnce: j['vo'] == true,
    openedAt: DateTime.tryParse(j['op'] as String? ?? ''),
  );
}
