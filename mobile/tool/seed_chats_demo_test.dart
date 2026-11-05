// One-off tool: lets the dummy members write to the phone account's matches, encrypted the
// way the app does it. Run with: DUMMY_PW=... flutter test tool/seed_chats_demo_test.dart
// Not part of the test suite and not committed.
import 'dart:io';

import 'package:connectme/core/network/api_client.dart';
import 'package:connectme/core/network/token_store.dart';
import 'package:connectme/features/chat/crypto/crypto_service.dart';
import 'package:connectme/features/chat/crypto/persistent_signal_store.dart';
import 'package:connectme/features/chat/crypto/secret_store.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/data/chat_repository.dart';
import 'package:connectme/features/chat/data/chat_security.dart';
import 'package:flutter_test/flutter_test.dart';

class _Mem implements TokenStore {
  Tokens? t;
  @override
  Future<Tokens?> read() async => t;
  @override
  Future<void> write(Tokens tokens) async => t = tokens;
  @override
  Future<void> clear() async => t = null;
}

Future<void> speak(String email, List<MessagePayload> msgs, {Duration gap = const Duration(milliseconds: 700)}) async {
  final pw = Platform.environment['DUMMY_PW']!;
  final store = _Mem();
  final api = ApiClient(baseUrl: 'http://127.0.0.1:8080', tokens: store);
  final login = await api.postMap('/auth/login', body: {'email': email, 'password': pw});
  await store.write(Tokens(access: login['access_token'] as String, refresh: login['refresh_token'] as String));
  final secrets = MemorySecretStore();
  final crypto = CryptoService(PersistentSignalStore(secrets, email));
  final repo = ChatRepository(api);
  final sec = ChatSecurity(crypto: crypto, repo: repo, secrets: secrets, ns: email);
  await sec.ensureReady();
  final conv = (await repo.conversations()).firstWhere((c) => c.title == 'Reporter');
  for (final m in msgs) {
    final ct = await sec.encryptDirect(conv.id, m.encode());
    await repo.send(conv.id, type: m.type, ciphertextB64: ct);
    await Future<void>.delayed(gap);
  }
  // ignore: avoid_print
  print('$email sent ${msgs.length}');
}

void main() {
  test('the dummy members write', () async {
    final at = DateTime.now().add(const Duration(days: 1, hours: 3));
    await speak('amara@dummy.example.test', [
      MessagePayload.text('Hey! Your profile made me smile. Reporter by trade, wanderer by weekend?'),
      MessagePayload.text('I was just at the new ceramics studio in Haizhu. Have you been?'),
      MessagePayload.card({'k': 'poll', 'q': 'Saturday morning market: where shall we meet?', 'o': ['At the entrance', 'The coffee cart', 'Surprise me']}, 'Poll: Saturday morning market: where shall we meet?'),
    ]);
    await speak('leo@dummy.example.test', [
      MessagePayload.text('Hi there! Fellow dog person. What is yours called?'),
      MessagePayload.text('I make ramen on Sundays and you are very welcome to critique it.'),
      MessagePayload.card({'k': 'invite', 't': 'Ramen night', 'at': at.toUtc().toIso8601String(), 'p': 'Noodle Alley, Beiyuan Road'}, 'Date invite: Ramen night'),
    ]);
    await speak('sofia@dummy.example.test', [
      MessagePayload.text('Late swim at the hotel pool tonight? Heard you are staying here too.'),
    ]);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
