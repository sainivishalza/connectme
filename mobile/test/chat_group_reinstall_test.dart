// A member who reinstalls has a new identity key. The others must be told, nothing
// may go to the new key before they agree, and once they do both sides can read
// each other again.
import 'dart:convert';
import 'dart:typed_data';

import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/chat/chat_controller.dart';
import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/crypto/crypto_service.dart';
import 'package:connectme/features/chat/crypto/persistent_signal_store.dart';
import 'package:connectme/features/chat/crypto/secret_store.dart';
import 'package:connectme/features/chat/data/chat_repository.dart';
import 'package:connectme/features/chat/data/chat_security.dart';
import 'package:connectme/features/chat/data/chat_seen.dart';
import 'package:connectme/features/chat/data/message_cache.dart';
import 'package:connectme/features/chat/screens/chat_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';
import 'helpers.dart';

const _gm = 'gm-1';

class _Server extends FakeServer {
  _Server() : super(() async => <String, dynamic>{});
  final mailbox = <({String from, String ciphertext})>[];
  final members = <Map<String, dynamic>>[];
  final sent = <String>[]; // envelopes Alice posted, in order

  @override
  Future<List<({String from, String ciphertext})>> fetchEnvelopes(String gmId) async {
    final out = List.of(mailbox);
    mailbox.clear();
    return out;
  }

  @override
  Future<List<Map<String, dynamic>>> groupBundles(String gmId) async => List.of(members);

  @override
  Future<void> sendEnvelope(String gmId, String toToken, String ciphertextB64) async => sent.add(ciphertextB64);
}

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

/// One phone of the other member.
Future<CryptoService> _bobsPhone() async {
  final c = CryptoService(PersistentSignalStore(MemorySecretStore(), 'bob'));
  await c.ensureKeys();
  return c;
}

class _World {
  final secrets = MemorySecretStore();
  final server = _Server();
  late final CryptoService alice = CryptoService(PersistentSignalStore(secrets, 'alice'));
  late final ChatSecurity sec = ChatSecurity(crypto: alice, repo: server, secrets: secrets, ns: 'alice', recheck: Duration.zero);

  Future<void> list(CryptoService bob) async {
    server.members
      ..clear()
      ..add({'member_token': 'tokB', ...await _bundle(bob)});
  }

  /// Alice has been talking with Bob's first phone.
  static Future<_World> talking() async {
    final w = _World();
    await w.alice.ensureKeys();
    await w.list(await _bobsPhone());
    await w.sec.encryptGroup(_gm, 'hello'.codeUnits);
    expect(w.server.sent, hasLength(1));
    return w;
  }

  /// Bob's new phone posts its group key to Alice and writes.
  Future<String> bobWrites(CryptoService bob, String text) async {
    final toAlice = await _bundle(alice);
    final env = await bob.encryptDirect('tokA', await bob.myDistribution(_gm), () async => toAlice);
    server.mailbox.add((from: 'tokB', ciphertext: base64.encode(env)));
    return base64.encode(await bob.encryptGroup(_gm, Uint8List.fromList(utf8.encode(text))));
  }
}

void main() {
  test('a reinstalled member is noticed and gets nothing before approval', () async {
    final w = await _World.talking();
    expect(await w.sec.changedMembers(_gm), isEmpty);

    await w.list(await _bobsPhone()); // a new install
    await w.sec.encryptGroup(_gm, 'still here'.codeUnits);
    expect(await w.sec.changedMembers(_gm), {'tokB'});
    expect(w.server.sent, hasLength(1), reason: 'nothing goes to a key I have not accepted');
  });

  test('after approval both sides read each other again', () async {
    final w = await _World.talking();
    final bob2 = await _bobsPhone();
    await w.list(bob2);
    final fromBob = await w.bobWrites(bob2, 'new phone');
    await w.sec.prepareGroup(_gm);
    expect(await w.sec.changedMembers(_gm), {'tokB'});
    await expectLater(w.sec.decryptGroup(_gm, 'tokB', fromBob), throwsA(anything));

    await w.sec.trustChangedMembers(_gm);
    expect(await w.sec.changedMembers(_gm), isEmpty);
    // The key Bob posted before approval was kept, not lost.
    expect(utf8.decode(await w.sec.decryptGroup(_gm, 'tokB', fromBob)), 'new phone');
    // And Alice's key went to the new phone, which can now read her.
    expect(w.server.sent, hasLength(2));
    final dist = await bob2.decryptDirect('tokA', base64.decode(w.server.sent.last));
    await bob2.acceptDistribution(_gm, 'tokA', dist);
    final fromAlice = await w.sec.encryptGroup(_gm, 'welcome back'.codeUnits);
    expect(utf8.decode(await bob2.decryptGroup(_gm, 'tokA', base64.decode(fromAlice))), 'welcome back');
  });

  ProviderContainer app(_World w) {
    final c = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(fakeClient((o) async => Reply(404))),
      chatRepositoryProvider.overrideWithValue(w.server),
      chatSecurityProvider.overrideWithValue(w.sec),
      messageCacheProvider.overrideWithValue(MessageCache(w.secrets, 'alice')),
      chatSeenProvider.overrideWithValue(ChatSeen(w.secrets, 'alice')),
      secretStoreProvider.overrideWithValue(w.secrets),
      realtimeProvider.overrideWithValue(FakeRealtime()),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('the group chat flags it but keeps sending to the others', () async {
    final w = await _World.talking();
    await w.list(await _bobsPhone());
    final c = app(w);
    final provider = chatControllerProvider((id: _gm, group: true));
    c.listen(provider, (_, _) {});
    expect((await c.read(provider.future)).identityChanged, isTrue);
    await c.read(provider.notifier).sendText('hi all');
    expect(w.server.sends, 1);

    await c.read(provider.notifier).trustNewKey();
    expect(c.read(provider).requireValue.identityChanged, isFalse);
  });

  testWidgets('the group chat explains it and offers the choice', (t) async {
    t.view.physicalSize = const Size(393, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final w = (await t.runAsync(() async {
      final w = await _World.talking();
      await w.list(await _bobsPhone());
      return w;
    }))!;
    final c = app(w);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: AppTheme.light(), home: const ChatScreen(convId: _gm, isGroup: true)),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    expect(find.text("A member's security key changed"), findsOneWidget);
    await t.tap(find.text('Review'));
    await settle();
    expect(find.textContaining('no security code'), findsOneWidget);
    expect(find.byKey(const Key('safety_number')), findsNothing);
    await t.tap(find.byKey(const Key('trust_new_key')));
    await settle();
    expect(find.text("A member's security key changed"), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
