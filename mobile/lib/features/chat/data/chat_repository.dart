import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import 'chat_models.dart';
import 'chat_seen.dart';

/// Raw server message (ciphertext still encrypted).
class WireMessage {
  WireMessage({
    required this.id,
    required this.type,
    required this.ciphertext,
    required this.fromMe,
    required this.senderToken,
    required this.createdAt,
    this.mediaId,
    this.burnAfterS = 0,
    this.readAt,
    this.viewOnce = false,
    this.openedAt,
  });

  final bool viewOnce;
  final DateTime? openedAt;
  final String id;
  final String type;
  final String ciphertext; // base64 of [type byte | signal bytes]
  final bool fromMe;
  final String senderToken;
  final DateTime createdAt;
  final String? mediaId;
  final int burnAfterS;
  final DateTime? readAt;

  factory WireMessage.fromJson(Map<String, dynamic> j) => WireMessage(
    id: j['id'] as String? ?? '',
    type: j['type'] as String? ?? 'text',
    ciphertext: j['ciphertext'] as String? ?? '',
    fromMe: j['from_me'] == true,
    senderToken: j['sender_token'] as String? ?? '',
    createdAt:
        DateTime.tryParse(j['created_at'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
    mediaId: (j['media_id'] as String?)?.isEmpty ?? true
        ? null
        : j['media_id'] as String,
    burnAfterS: (j['burn_after_s'] as num?)?.toInt() ?? 0,
    readAt: DateTime.tryParse(j['read_at'] as String? ?? '')?.toLocal(),
    viewOnce: j['view_once'] == true,
    openedAt: DateTime.tryParse(j['opened_at'] as String? ?? '')?.toLocal(),
  );
}

class ChatRepository {
  ChatRepository(this._api);
  final ApiClient _api;

  // --- keys ---
  Future<void> uploadKeys(Map<String, dynamic> payload) =>
      _api.post('/chat/keys', body: payload);

  Future<int> preKeyCount() async =>
      ((await _api.getMap('/chat/keys/count'))['one_time_prekeys'] as num?)
          ?.toInt() ??
      0;

  Future<Map<String, dynamic>> peerBundle(String matchId) =>
      _api.getMap('/chat/keys/$matchId');

  Future<List<Map<String, dynamic>>> groupBundles(String gmId) async {
    final m = await _api.getMap('/chat/groups/$gmId/keys');
    return (m['members'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> sendEnvelope(
    String gmId,
    String toToken,
    String ciphertextB64,
  ) => _api.post(
    '/chat/groups/$gmId/envelopes',
    body: {'to': toToken, 'ciphertext': ciphertextB64},
  );

  Future<List<({String from, String ciphertext})>> fetchEnvelopes(
    String gmId,
  ) async {
    final m = await _api.getMap('/chat/groups/$gmId/envelopes');
    return [
      for (final e in (m['envelopes'] as List? ?? []).whereType<Map>())
        (
          from: e['from'] as String? ?? '',
          ciphertext: e['ciphertext'] as String? ?? '',
        ),
    ];
  }

  // --- messages ---
  Future<List<WireMessage>> messages(String convId, {String? before}) async {
    final m = await _api.getMap(
      '/chat/matches/$convId/messages',
      query: {'before': ?before},
    );
    return listOf(m['messages'], WireMessage.fromJson);
  }

  Future<WireMessage> send(
    String convId, {
    required String type,
    required String ciphertextB64,
    String? mediaId,
    int burnAfterS = 0,
    bool viewOnce = false,
  }) async => WireMessage.fromJson(
    await _api.postMap(
      '/chat/matches/$convId/messages',
      body: {
        'type': type,
        'ciphertext': ciphertextB64,
        'media_id': ?mediaId,
        'burn_after_s': burnAfterS,
        if (viewOnce) 'view_once': true,
      },
    ),
  );

  /// The newest message the other person sent, per conversation. Ids only.
  Future<List<LatestIncoming>> latest() async =>
      listOf((await _api.getMap('/chat/latest'))['latest'], LatestIncoming.fromJson);

  Future<void> markRead(String convId) =>
      _api.post('/chat/matches/$convId/read');
  Future<void> unsendMessage(String convId, String messageId) =>
      _api.delete('/chat/matches/$convId/messages/$messageId');

  Future<void> deleteConversation(String convId) =>
      _api.delete('/chat/matches/$convId');

  Future<String> uploadMedia(String convId, Uint8List encrypted, {bool video = false}) async =>
      (await _api.postBytes(
            '/chat/matches/$convId/media${video ? '?kind=video' : ''}',
            encrypted,
          ))['media_id']
          as String;

  Future<Uint8List> downloadMedia(String mediaId) =>
      _api.getBytes('/chat/media/$mediaId');

  // --- conversation list ---
  Future<List<Conversation>> conversations() async {
    final matches = listOf(
      (await _api.getMap('/matching/matches', query: {'limit': 50}))['matches'],
      MatchView.fromJson,
    );
    final groups = listOf(
      (await _api.getMap('/groups/matches'))['matches'],
      GroupMatch.fromJson,
    );
    return [
      for (final g in groups)
        Conversation(
          id: g.id,
          title: g.other.name,
          subtitle: ['Group date', g.other.activityName].where((s) => s.isNotEmpty).join(', '),
          isGroup: true,
        ),
      for (final m in matches)
        Conversation(
          id: m.id,
          title: m.profile.title,
          subtitle: [
            if (m.compatScore != null) '${m.compatScore}% match',
            // The title already says "Anonymous": this line says where you met.
            m.profile.anonymous ? _matchIn(m.mode) : m.profile.intro,
          ].where((s) => s.isNotEmpty).join(', '),
          isGroup: false,
          anonymous: m.profile.anonymous,
          photoPath: m.profile.photos.isEmpty ? null : m.profile.photos.first,
          peerRef: m.profile.ref,
          randomExpiresAt: m.randomExpiresAt,
          randomKeptByMe: m.randomKeptByMe,
          voiceStep: m.profile.anonymous ? m.voice : null,
          revealTimer: m.profile.anonymous ? m.revealTimer : null,
          myOpeningNote: m.myComment,
          theirOpeningNote: m.theirComment,
          myOpeningAbout: m.myAbout,
          theirOpeningAbout: m.theirAbout,
        ),
    ];
  }
}

/// "Hotel match", from the mode a match was made in.
String _matchIn(String mode) => mode.isEmpty ? 'Anonymous match' : '${mode[0].toUpperCase()}${mode.substring(1)} match';

final chatRepositoryProvider = Provider<ChatRepository>(
  (ref) => ChatRepository(ref.watch(apiClientProvider)),
);

final conversationsProvider = FutureProvider.autoDispose<List<Conversation>>(
  (ref) => ref.watch(chatRepositoryProvider).conversations(),
);
