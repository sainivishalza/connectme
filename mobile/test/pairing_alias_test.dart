import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/discovery/widgets/filter_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Conversation _conv({String? peerRef}) => Conversation(id: 'm1', title: 'Anonymous', subtitle: '', isGroup: false, anonymous: true, peerRef: peerRef);

void main() {
  test('a random pairing partner is known by an alias that works for report and block only', () {
    expect(_conv(peerRef: 'pairing:6f0c0f3e-1111-2222-3333-444455556666').peerIsPairing, isTrue);
    expect(_conv(peerRef: '6f0c0f3e-1111-2222-3333-444455556666').peerIsPairing, isFalse, reason: 'an ordinary match keeps its profile reference');
    expect(_conv().peerIsPairing, isFalse);
  });

  testWidgets('the filter sheet calls the relationship goal "Goal", never "Looking for"', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const ProviderScope(child: MaterialApp(home: Scaffold(body: FilterSheet()))));
    await t.pumpAndSettle();
    expect(find.text('Goal'), findsOneWidget);
    expect(find.text('Looking for'), findsNothing, reason: 'the stored looking-for value is a different thing, and "looking for company" is a hotel Stay purpose');
  });
}
