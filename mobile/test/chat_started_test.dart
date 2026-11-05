import 'package:connectme/features/chat/chat_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

void main() {
  test('a chat is not started until a message of it is on the device, and the list hears about it at once', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    // Something must be watching, as the chat list is.
    rig.container.listen(startedChatsProvider, (_, _) {});
    await rig.load();
    expect(await rig.container.read(startedChatsProvider.future), isEmpty, reason: 'nothing said yet');

    await rig.ctrl.sendText('hello');
    expect(await rig.container.read(startedChatsProvider.future), {conv}, reason: 'sending makes it started, with no refresh');
  });

  test('receiving a message makes it started too', () async {
    final rig = await Rig.create();
    addTearDown(rig.container.dispose);
    rig.container.listen(startedChatsProvider, (_, _) {});
    await rig.load();
    expect(await rig.container.read(startedChatsProvider.future), isEmpty);

    final ct = await rig.bobSays('hi Alice');
    rig.server.fromBob(ct);
    await rig.ctrl.refresh();
    expect(await rig.container.read(startedChatsProvider.future), {conv});
  });
}
