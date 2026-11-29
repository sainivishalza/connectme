// A member of a group can post their key after you have opened the chat. Their
// first message must still be readable as it arrives, not only after reopening.
import 'dart:convert';
import 'dart:typed_data';

import 'package:connectme/features/chat/chat_controller.dart';
import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/crypto/crypto_service.dart';
import 'package:connectme/features/chat/crypto/persistent_signal_store.dart';
import 'package:connectme/features/chat/crypto/secret_store.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/data/chat_repository.dart';
import 'package:connectme/features/chat/data/chat_security.dart';
import 'package:connectme/features/chat/data/chat_seen.dart';
import 'package:connectme/features/chat/data/message_cache.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

class _GroupServer extends FakeServer {
  _GroupServer() : super(() async => <String, dynamic>{});
  final mailbox = <({String from, String ciphertext})>[];

  @override
  Future<List<({String from, String ciphertext})>> fetchEnvelopes(String gmId) async {
    final out = List.of(mailbox);
    mailbox.clear(); // the server hands each envelope over once
    return out;
  }

  /// The members who have set up keys, as the server would list them now.
  final members = <Map<String, dynamic>>[];
  final sentTo = <String>[];
  var keyRequests = 0;
  var keysFail = false;

  @override
  Future<List<Map<String, dynamic>>> groupBundles(String gmId) async {
    keyRequests++;
    if (keysFail) throw StateError('rate limited');
    return List.of(members);
  }

  @override
  Future<void> sendEnvelope(String gmId, String toToken, String ciphertextB64) async => sentTo.add(toToken);
}

Future<Map<String, dynamic>> _member(String token) async {
  final crypto = CryptoService(PersistentSignalStore(MemorySecretStore(), token));
  await crypto.ensureKeys();
  return {'member_token': token, ...await _bundle(crypto)};
}

Future<(ChatSecurity, _GroupServer)> _alice({Duration recheck = Duration.zero}) async {
  final secrets = MemorySecretStore();
  final alice = CryptoService(PersistentSignalStore(secrets, 'alice'));
  await alice.ensureKeys();
  final server = _GroupServer();
  return (ChatSecurity(crypto: alice, repo: server, secrets: secrets, ns: 'alice', recheck: recheck), server);
}

/// The bundle another member would be handed for [of], read from its own store
/// (its one-time keys are already marked as uploaded by then).
Future<Map<String, dynamic>> _bundle(CryptoService of) async {
  final store = of.store;
  final identity = await store.getIdentityKeyPair();
  final spk = (await store.loadSignedPreKeys()).first;
  final preId = (await store.preKeyIds()).first;
  final pre = await store.loadPreKey(preId);
  return {
    'registration_id': await store.getLocalRegistrationId(),
    'identity_key': base64.encode(identity.getPublicKey().serialize()),
    'signed_prekey_id': spk.id,
    'signed_prekey': base64.encode(spk.getKeyPair().publicKey.serialize()),
    'signed_prekey_sig': base64.encode(spk.signature),
    'prekey': {'key_id': preId, 'public_key': base64.encode(pre.getKeyPair().publicKey.serialize())},
  };
}

void main() {
  test('a member who sets up keys later is sent my key too, and nobody twice', () async {
    final (sec, server) = await _alice();
    server.members.add(await _member('tokB'));
    await sec.encryptGroup('gm-1', 'one'.codeUnits);
    expect(server.sentTo, ['tokB']);

    server.members.add(await _member('tokC'));
    await sec.encryptGroup('gm-1', 'two'.codeUnits);
    await sec.prepareGroup('gm-1');
    expect(server.sentTo, ['tokB', 'tokC']);
  });

  test('it does not ask the server for keys before every message', () async {
    final (sec, server) = await _alice(recheck: const Duration(minutes: 2));
    server.members.add(await _member('tokB'));
    for (var i = 0; i < 5; i++) {
      await sec.encryptGroup('gm-1', 'hi'.codeUnits);
    }
    expect(server.keyRequests, 1);
  });

  test('a failed look for new members does not stop me writing to the others', () async {
    final (sec, server) = await _alice();
    server.members.add(await _member('tokB'));
    await sec.encryptGroup('gm-1', 'one'.codeUnits);
    server.keysFail = true;
    await sec.encryptGroup('gm-1', 'two'.codeUnits);
    expect(server.sentTo, ['tokB']);
  });

  test("a member's first group message is readable even if their key came after you opened the chat", () async {
    const group = 'gm-1';
    final secrets = MemorySecretStore();
    final alice = CryptoService(PersistentSignalStore(secrets, 'alice'));
    final bob = CryptoService(PersistentSignalStore(MemorySecretStore(), 'bob'));
    await alice.ensureKeys();
    await bob.ensureKeys();
    final server = _GroupServer();
    final rt = FakeRealtime();
    final container = ProviderContainer(overrides: [
      chatRepositoryProvider.overrideWithValue(server),
      chatSecurityProvider.overrideWithValue(ChatSecurity(crypto: alice, repo: server, secrets: secrets, ns: 'alice')),
      messageCacheProvider.overrideWithValue(MessageCache(secrets, 'alice')),
      chatSeenProvider.overrideWithValue(ChatSeen(secrets, 'alice')),
      secretStoreProvider.overrideWithValue(secrets),
      realtimeProvider.overrideWithValue(rt),
    ]);
    addTearDown(container.dispose);
    final provider = chatControllerProvider((id: group, group: true));
    container.listen(provider, (_, _) {});
    await container.read(provider.future); // opened: the mailbox is still empty

    // Now Bob joins in: his key goes to Alice's mailbox, then he writes.
    final aliceBundle = await _bundle(alice);
    final envelope = await bob.encryptDirect('tokA', await bob.myDistribution(group), () async => aliceBundle);
    server.mailbox.add((from: 'tokB', ciphertext: base64.encode(envelope)));
    final sealed = await bob.encryptGroup(group, Uint8List.fromList(MessagePayload.text('hello group').encode()));
    rt.msg.add({
      'id': 'm1',
      'match_id': group,
      'type': 'text',
      'ciphertext': base64.encode(sealed),
      'from_me': false,
      'sender_token': 'tokB',
      'created_at': DateTime(2026, 1, 1).toIso8601String(),
    });
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final message = container.read(provider).requireValue.messages.single;
    expect(message.kind, MsgKind.text, reason: message.text);
    expect(message.text, 'hello group');
  });
}
