import 'package:connectme/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

void main() {
  test('writing to someone who has never opened the app says so, and leaves nothing pending', () async {
    final rig = await Rig.create(bundle: () async => throw ApiException(404, 'not found'));
    addTearDown(rig.container.dispose);
    await rig.load();

    await expectLater(
      rig.ctrl.sendText('hello'),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', contains("haven't opened ConnectMe"))),
    );
    expect(rig.state.messages, isEmpty, reason: 'a failed message must not stay on screen as if sent');
    expect(rig.server.sends, 0);
  });

  test('an unexpected failure while encrypting gets a plain message, not a generic one', () async {
    final rig = await Rig.create(bundle: () async => throw StateError('boom'));
    addTearDown(rig.container.dispose);
    await rig.load();

    await expectLater(
      rig.ctrl.sendText('hello'),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', contains("couldn't be encrypted"))),
    );
    expect(rig.state.messages, isEmpty);
  });

  test('a server error other than "no keys" is passed on unchanged', () async {
    final rig = await Rig.create(bundle: () async => throw ApiException(429, 'slow down'));
    addTearDown(rig.container.dispose);
    await rig.load();

    await expectLater(
      rig.ctrl.sendText('hello'),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', 'slow down')),
    );
  });
}
