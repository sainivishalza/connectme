import '../crypto/secret_store.dart';

/// The newest message the other person sent in a conversation, from the server.
class LatestIncoming {
  const LatestIncoming({required this.matchId, required this.messageId, required this.read});
  final String matchId;
  final String messageId;
  final bool read;

  factory LatestIncoming.fromJson(Map<String, dynamic> j) => LatestIncoming(
        matchId: j['match_id'] as String? ?? '',
        messageId: j['message_id'] as String? ?? '',
        read: j['read'] == true,
      );
}

/// Whether [latest] is news here. [seen] is the newest incoming message this
/// phone has shown; before it has one, the server's read mark decides.
/// Message ids sort by time, so an unsent newest message is not news.
bool isUnread(LatestIncoming latest, String? seen) =>
    seen == null ? !latest.read : latest.messageId.compareTo(seen) > 0;

/// What the chat list needs to know about messages: which conversations have one
/// from the other person, and which of those are unread.
class ChatNews {
  const ChatNews({this.incoming = const {}, this.unread = const {}});
  final Set<String> incoming;
  final Set<String> unread;
}

/// Remembers, on this phone only, the newest incoming message shown per
/// conversation. Nothing here is sent anywhere.
class ChatSeen {
  ChatSeen(this._s, this.ns);
  final SecretStore _s;
  final String ns;

  String _k(String conv) => 'chat.seen.$ns.$conv';

  Future<String?> of(String conv) => _s.read(_k(conv));

  Future<void> mark(String conv, String messageId) async {
    final cur = await of(conv);
    if (cur != null && cur.compareTo(messageId) >= 0) return;
    await _s.write(_k(conv), messageId);
  }
}
