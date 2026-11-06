import '../chat_controller.dart';
import 'chat_models.dart';
import 'message_cache.dart';

/// One message that matched a search.
class SearchHit {
  const SearchHit({required this.convId, required this.convTitle, required this.message, required this.start, required this.end});
  final String convId;
  final String convTitle;
  final ChatMessage message;

  /// Where the match sits in [message.text].
  final int start;
  final int end;
}

/// Searches the messages stored on this device.
///
/// Chats are end-to-end encrypted, so the server cannot search them and there
/// is nothing to search but what this device has already decrypted and cached.
/// Messages that were unsent, or have burned, are not found; a message that
/// has not been opened on this device yet cannot be found either.
/// Disappearing messages are excluded altogether.
class MessageSearch {
  MessageSearch(this._cache);
  final MessageCache _cache;

  /// Case-insensitive, accent-insensitive search for [query] in the given
  /// conversations (id to title), newest matches first.
  Future<List<SearchHit>> search(String query, Map<String, String> conversations, {int limit = 100, DateTime? now}) async {
    final q = _fold(query.trim());
    if (q.length < 2) return const [];
    final hits = <SearchHit>[];
    for (final e in conversations.entries) {
      final cached = await _cache.load(e.key);
      final ordered = cached.values.toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      // The same rules as the chat itself: unsent and burned messages are gone.
      final visible = ChatState(messages: ordered).visible(now ?? DateTime.now());
      for (final m in visible) {
        // Disappearing messages are never searchable: the cache does not know
        // whether they were read, so we cannot tell whether they have burned.
        if (m.kind != MsgKind.text || m.text.isEmpty || m.burnAfterS > 0) continue;
        final at = _fold(m.text).indexOf(q);
        if (at >= 0) hits.add(SearchHit(convId: e.key, convTitle: e.value, message: m, start: at, end: at + q.length));
      }
    }
    hits.sort((a, b) => b.message.createdAt.compareTo(a.message.createdAt));
    return hits.length > limit ? hits.sublist(0, limit) : hits;
  }

  /// Lower-cases and strips common accents so "cafe" finds "Café". The result
  /// has the same length as the input, so match positions still line up.
  static String _fold(String s) {
    const from = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
    const to = 'aaaaaaceeeeiiiinooooouuuuyy';
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final c = String.fromCharCode(r);
      final i = from.indexOf(c);
      b.write(i >= 0 ? to[i] : c);
    }
    return b.toString();
  }
}
