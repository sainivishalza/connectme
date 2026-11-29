import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../crypto/crypto_service.dart';
import '../crypto/secret_store.dart';
import 'chat_repository.dart';

/// Orchestrates end-to-end encryption for chats: key publication, pairwise
/// sessions, group sender keys and attachment encryption. All plaintext and
/// private keys stay on this device.
class ChatSecurity {
  ChatSecurity({
    required this.crypto,
    required this.repo,
    required this.secrets,
    required this.ns,
    this.recheck = const Duration(minutes: 2),
  });

  final CryptoService crypto;
  final ChatRepository repo;
  final SecretStore secrets;
  final String ns;

  /// How often a group chat looks for members to send my key to.
  final Duration recheck;

  String _flag(String name) => 'chatsec.$ns.$name';

  /// Generates keys on first run, publishes them, and tops up one-time keys
  /// when the server's supply is low. Safe to call repeatedly.
  Future<void> ensureReady() async {
    await crypto.ensureKeys();
    if (await secrets.read(_flag('published')) == null) {
      final payload = await crypto.uploadPayload();
      await repo.uploadKeys(payload);
      await crypto.markUploaded(payload);
      await secrets.write(_flag('published'), '1');
      return;
    }
    final more = await crypto.replenishIfNeeded(await repo.preKeyCount());
    if (more != null) {
      await repo.uploadKeys(more);
      await crypto.markUploaded(more);
    }
  }

  // --- 1:1 -------------------------------------------------------------

  Future<String> encryptDirect(String convId, List<int> plaintext) async {
    final bytes = await crypto.encryptDirect(
      convId,
      Uint8List.fromList(plaintext),
      () => repo.peerBundle(convId),
    );
    return base64.encode(bytes);
  }

  Future<String?> safetyNumber(String convId) => crypto.safetyNumber(convId);
  Future<void> trustNewIdentity(String convId) => crypto.trustNewIdentity(convId);

  Future<Uint8List> decryptDirect(String convId, String ciphertextB64) => crypto
      .decryptDirect(convId, Uint8List.fromList(base64.decode(ciphertextB64)));

  // --- groups ----------------------------------------------------------

  /// Receives other members' sender keys from the mailbox, and sends mine,
  /// through their pairwise session, to every member who has not had it yet.
  Future<void> prepareGroup(String convId) async {
    for (final e in await repo.fetchEnvelopes(convId)) {
      try {
        final dist = await crypto.decryptDirect(
          e.from,
          Uint8List.fromList(base64.decode(e.ciphertext)),
        );
        await crypto.acceptDistribution(convId, e.from, dist);
      } catch (_) {
        // A bad envelope must not block the rest.
      }
    }
    await _shareMyKey(convId);
  }

  final _lookedAt = <String, DateTime>{};

  /// A member may set up keys long after I first wrote, so this looks again
  /// every [recheck] and sends only to members it has not reached.
  Future<void> _shareMyKey(String convId) async {
    final last = _lookedAt[convId];
    if (last != null && DateTime.now().difference(last) < recheck) return;
    final served = {...?(await secrets.read(_flag('served.$convId')))?.split(',')};
    final List<Map<String, dynamic>> members;
    try {
      members = await repo.groupBundles(convId);
    } catch (_) {
      // Those already reached can still read me; look again next time.
      if (served.isEmpty) rethrow;
      return;
    }
    final fresh = [
      for (final m in members)
        if ((m['member_token'] as String? ?? '').isNotEmpty && !served.contains(m['member_token'])) m,
    ];
    if (fresh.isNotEmpty) {
      final dist = await crypto.myDistribution(convId);
      for (final m in fresh) {
        final token = m['member_token'] as String;
        final env = await crypto.encryptDirect(token, dist, () async => m);
        await repo.sendEnvelope(convId, token, base64.encode(env));
        served.add(token);
        await secrets.write(_flag('served.$convId'), served.join(','));
      }
    }
    _lookedAt[convId] = DateTime.now();
  }

  Future<String> encryptGroup(String convId, List<int> plaintext) async {
    await prepareGroup(convId);
    return base64.encode(
      await crypto.encryptGroup(convId, Uint8List.fromList(plaintext)),
    );
  }

  Future<Uint8List> decryptGroup(
    String convId,
    String senderToken,
    String ciphertextB64,
  ) => crypto.decryptGroup(
    convId,
    senderToken,
    Uint8List.fromList(base64.decode(ciphertextB64)),
  );

  // --- attachments -----------------------------------------------------

  static final _aes = AesGcm.with256bits();

  /// Encrypts an attachment with a fresh random key. Returns the blob to
  /// upload (nonce | ciphertext | mac) and the key (sent inside the message).
  static Future<({Uint8List blob, String key})> encryptAttachment(
    Uint8List data,
  ) async {
    final key = await _aes.newSecretKey();
    final box = await _aes.encrypt(data, secretKey: key);
    return (
      blob: Uint8List.fromList(box.concatenation()),
      key: base64.encode(await key.extractBytes()),
    );
  }

  static Future<Uint8List> decryptAttachment(
    Uint8List blob,
    String keyB64,
  ) async {
    final box = SecretBox.fromConcatenation(
      blob,
      nonceLength: 12,
      macLength: 16,
    );
    final clear = await _aes.decrypt(
      box,
      secretKey: SecretKey(base64.decode(keyB64)),
    );
    return Uint8List.fromList(clear);
  }
}
