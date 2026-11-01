import 'dart:convert';
import 'dart:typed_data';

import 'package:connectme/core/network/api_client.dart';
import 'package:connectme/features/chat/chat_controller.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/data/chat_security.dart';
import 'package:connectme/features/chat/voice/voice_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

Uint8List _bytes(int n) => Uint8List.fromList(List.generate(n, (i) => (i * 13) % 251));

/// Bob sends Alice an encrypted attachment the way his app would.
Future<void> _bobSendsMedia(Rig rig, String type, Uint8List data, {bool viewOnce = false, DateTime? openedAt, String text = ''}) async {
  final enc = await ChatSecurity.encryptAttachment(data);
  final id = 'bob-media-${rig.server.blobs.length + 1}';
  rig.server.blobs[id] = enc.blob;
  final ct = await rig.bobSendsPayload(MessagePayload.media(type: type, key: enc.key, mime: type == 'video' ? 'video/mp4' : 'image/jpeg', text: text));
  rig.server.fromBob(ct, mediaId: id, type: type, viewOnce: viewOnce, openedAt: openedAt);
}

void main() {
  openedNoticeTests();
  voiceOnceTests();

  test('a view-once photo is sent flagged, and the sender keeps no way to open it again', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    await rig.load();
    rig.ctrl.setBurn(60); // a disappearing timer must not stack on top
    await rig.ctrl.sendImage(_bytes(3000), viewOnce: true);

    expect(rig.server.stored.single.viewOnce, isTrue);
    expect(rig.server.stored.single.burnAfterS, 0);
    final mine = rig.state.messages.single;
    expect(mine.viewOnce, isTrue);
    expect(mine.mediaKey, isNull);
    expect(mine.mediaId, isNull);
    await expectLater(rig.ctrl.openViewOnce(mine), throwsA(isA<ApiException>()));

    // Still true after a restart: the cache must not hold the key either.
    rig.container.invalidate(chatControllerProvider((id: conv, group: false)));
    final again = (await rig.load()).messages.single;
    expect(again.mediaKey, isNull);
    expect(again.viewOnce, isTrue);
  });

  test('a view-once photo is taken back if the server did not keep it view-once', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    await rig.load();
    rig.server.dropViewOnce = true;
    await expectLater(rig.ctrl.sendImage(_bytes(1000), viewOnce: true), throwsA(isA<ApiException>()));
    expect(rig.server.unsent, hasLength(1), reason: 'the photo that went out as a normal one is deleted again');
    expect(rig.state.messages, isEmpty);
  });

  test('a view-once photo opens once for the person it was sent to', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    final photo = _bytes(4000);
    await _bobSendsMedia(rig, 'image', photo, viewOnce: true);
    final m = (await rig.load()).messages.single;
    expect(m.viewOnce, isTrue);
    expect(m.openedAt, isNull);
    expect(m.mediaKey, isNotNull);

    expect(await rig.ctrl.openViewOnce(m), photo);
    ChatMessage theMessage(ChatState st) => st.messages.firstWhere((x) => x.kind != MsgKind.control);
    final after = theMessage(rig.state);
    expect(after.openedAt, isNotNull);
    expect(after.mediaKey, isNull, reason: 'the key is dropped the moment it is opened');
    expect(after.mediaId, isNull);
    await expectLater(rig.ctrl.openViewOnce(after), throwsA(isA<ApiException>()));

    // The cache lost the key too, so a restart cannot open it again.
    rig.container.invalidate(chatControllerProvider((id: conv, group: false)));
    final reloaded = theMessage(await rig.load());
    expect(reloaded.openedAt, isNotNull);
    expect(reloaded.mediaKey, isNull);
  });

  test('a message the server reports as opened shows as opened and is never decrypted', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    // What the server keeps of an opened view-once message: no ciphertext, no media.
    rig.server.fromBob('', type: 'image', viewOnce: true, openedAt: DateTime.now());
    final m = (await rig.load()).messages.single;
    expect(m.kind, MsgKind.image);
    expect(m.viewOnce, isTrue);
    expect(m.openedAt, isNotNull);
    expect(m.mediaKey, isNull);
  });

  test('a video is encrypted, uploaded as a video, and carries its length inside the encryption', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    await rig.load();
    final clip = _bytes(5000);
    await rig.ctrl.sendVideo(clip, seconds: 12);

    expect(rig.server.uploads.single, 'video');
    final w = rig.server.stored.single;
    expect(w.type, 'video');
    expect(w.viewOnce, isFalse);
    final blob = rig.server.blobs.values.single;
    expect(blob.length, greaterThan(clip.length));
    final plain = await rig.bob.decryptDirect(conv, Uint8List.fromList(base64.decode(w.ciphertext)));
    final p = MessagePayload.decode(plain)!;
    expect(p.type, 'video');
    expect(p.text, '12');
    expect(await ChatSecurity.decryptAttachment(blob, p.key!), clip);

    final mine = rig.state.messages.single;
    expect(mine.kind, MsgKind.video);
    expect(await rig.ctrl.openAttachment(mine), clip, reason: 'a normal video can be watched again');
  });

  test('a received video is a video message with its length', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    final clip = _bytes(2500);
    await _bobSendsMedia(rig, 'video', clip, text: '7');
    final m = (await rig.load()).messages.single;
    expect(m.kind, MsgKind.video);
    expect(m.text, '7');
    expect(m.viewOnce, isFalse);
    expect(await rig.ctrl.openAttachment(m), clip);
  });
}

void openedNoticeTests() {
  test('the sender sees "opened" as soon as the other person opens a view-once photo', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    await rig.load();
    await rig.ctrl.sendImage(_bytes(800), viewOnce: true);
    final sent = rig.state.messages.single;
    expect(rig.state.visible(DateTime.now()).single.openedAt, isNull);

    rig.server.fromBob(await rig.bobSendsPayload(MessagePayload.opened(sent.id)));
    await rig.ctrl.refresh();
    final shown = rig.state.visible(DateTime.now()).single;
    expect(shown.openedAt, isNotNull);
    expect(shown.mediaKey, isNull);
    expect(rig.state.visible(DateTime.now()), hasLength(1), reason: 'the notice is not a bubble');
  });

  test('opening a view-once photo tells the sender, encrypted', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    await _bobSendsMedia(rig, 'image', _bytes(900), viewOnce: true);
    final m = (await rig.load()).messages.single;
    await rig.ctrl.openViewOnce(m);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final last = rig.server.stored.last;
    expect(last.fromMe, isTrue);
    final p = MessagePayload.decode(await rig.bob.decryptDirect(conv, Uint8List.fromList(base64.decode(last.ciphertext))))!;
    expect((p.ctl, p.target), ('opn', m.id));
  });

  test('a notice about a message that is not mine, or not view-once, or from me, changes nothing', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    await rig.load();
    await rig.ctrl.sendText('plain text');
    await rig.ctrl.sendImage(_bytes(700)); // a normal photo
    final ids = rig.state.messages.map((m) => m.id).toList();
    for (final id in ids) {
      rig.server.fromBob(await rig.bobSendsPayload(MessagePayload.opened(id)));
    }
    await rig.ctrl.refresh();
    expect(rig.state.visible(DateTime.now()).every((m) => m.openedAt == null), isTrue);
  });
}

void voiceOnceTests() {
  test('a view-once voice note is flagged, and the sender keeps no way to play it again', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    await rig.load();
    await rig.ctrl.sendVoice(VoiceClip(bytes: _bytes(1500), mime: 'audio/mp4', seconds: 9), viewOnce: true);
    expect(rig.server.stored.single.viewOnce, isTrue);
    expect(rig.server.stored.single.type, 'voice');
    final mine = rig.state.messages.single;
    expect(mine.kind, MsgKind.voice);
    expect(mine.viewOnce, isTrue);
    expect(mine.mediaKey, isNull);
    expect(mine.text, '9');
  });

  test('a received view-once voice note plays once', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    final clip = _bytes(1200);
    await _bobSendsMedia(rig, 'voice', clip, viewOnce: true, text: '4');
    final m = (await rig.load()).messages.single;
    expect(m.kind, MsgKind.voice);
    expect(await rig.ctrl.openViewOnce(m), clip);
    await expectLater(rig.ctrl.openViewOnce(rig.state.messages.firstWhere((x) => x.kind == MsgKind.voice)), throwsA(isA<ApiException>()));
  });
}
