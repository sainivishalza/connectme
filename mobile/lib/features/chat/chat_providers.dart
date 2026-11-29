import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../auth/auth_controller.dart';
import 'crypto/crypto_service.dart';
import 'crypto/persistent_signal_store.dart';
import 'crypto/secret_store.dart';
import 'data/chat_repository.dart';
import 'data/chat_seen.dart';
import 'data/chat_security.dart';
import 'data/message_cache.dart';
import 'data/realtime_client.dart';

final secretStoreProvider = Provider<SecretStore>((ref) => SecureSecretStore());

final _userIdProvider = Provider<String?>(
  (ref) => ref.watch(authControllerProvider.select((s) => s.userId)),
);

/// Null when signed out. Everything is namespaced by user id.
final chatSecurityProvider = Provider<ChatSecurity?>((ref) {
  final uid = ref.watch(_userIdProvider);
  if (uid == null) return null;
  final secrets = ref.watch(secretStoreProvider);
  return ChatSecurity(
    crypto: CryptoService(PersistentSignalStore(secrets, uid)),
    repo: ref.watch(chatRepositoryProvider),
    secrets: secrets,
    ns: uid,
  );
});

final messageCacheProvider = Provider<MessageCache?>((ref) {
  final uid = ref.watch(_userIdProvider);
  return uid == null ? null : MessageCache(ref.watch(secretStoreProvider), uid);
});

/// Ids of the conversations that have messages on this device. The server holds
/// only ciphertext, so it cannot say which chats have been started; this device can.
final startedChatsProvider = FutureProvider.autoDispose<Set<String>>((ref) async {
  final cache = ref.watch(messageCacheProvider);
  final all = await ref.watch(conversationsProvider.future);
  if (cache == null) return <String>{};
  return {
    for (final c in all)
      if (!c.isGroup && await cache.has(c.id)) c.id,
  };
});

final chatSeenProvider = Provider<ChatSeen?>((ref) {
  final uid = ref.watch(_userIdProvider);
  return uid == null ? null : ChatSeen(ref.watch(secretStoreProvider), uid);
});

/// What is new in the chat list. If it cannot be fetched the list still shows,
/// just without unread marks.
final chatNewsProvider = FutureProvider.autoDispose<ChatNews>((ref) async {
  final seen = ref.watch(chatSeenProvider);
  final repo = ref.watch(chatRepositoryProvider);
  // Fetched again whenever the conversations are.
  await ref.watch(conversationsProvider.future);
  if (seen == null) return const ChatNews();
  try {
    final latest = await repo.latest();
    return ChatNews(
      incoming: {for (final l in latest) l.matchId},
      unread: {
        for (final l in latest)
          if (isUnread(l, await seen.of(l.matchId))) l.matchId,
      },
    );
  } catch (_) {
    return const ChatNews();
  }
});

/// One socket per signed-in session; closed on sign-out.
final realtimeProvider = Provider<RealtimeClient?>((ref) {
  final uid = ref.watch(_userIdProvider);
  if (uid == null) return null;
  final c = SocketRealtimeClient(
    api: ref.watch(apiClientProvider),
    accessToken: () async =>
        (await ref.read(tokenStoreProvider).read())?.access,
  );
  ref.onDispose(c.dispose);
  c.connect();
  return c;
});
