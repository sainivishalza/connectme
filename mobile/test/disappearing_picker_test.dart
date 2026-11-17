import 'package:connectme/features/chat/widgets/chat_sheets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the timer picker says an unread message is deleted 30 days after it was sent at the latest', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => Scaffold(body: TextButton(key: const Key('open'), onPressed: () => pickBurnSeconds(c), child: const Text('open'))),
      ),
    ));
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('burn_limit_note')), findsOneWidget);
    expect(find.textContaining('30 days after it was sent'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
