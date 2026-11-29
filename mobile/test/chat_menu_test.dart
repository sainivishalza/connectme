import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/screens/chat_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

// The chat's three-dot menu as a member sees it, for each kind of conversation.
// It passes on the screen as it was before the menu moved onto
// ConversationCapabilities and must keep passing after: the labels, their order
// and what each row does are written out here by hand.

Conversation _conv({bool group = false, bool anonymous = false, String? peerRef = 'ref-1', DateTime? randomEnds}) =>
    Conversation(id: conv, title: 'Bob', subtitle: '', isGroup: group, anonymous: anonymous, peerRef: peerRef, randomExpiresAt: randomEnds);

Future<Rig> _open(WidgetTester t, Conversation c, {bool group = false, String? bobSays}) async {
  t.view.physicalSize = const Size(393, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final rig = await Rig.create();
  addTearDown(rig.container.dispose);
  rig.server.convs = [c];
  if (bobSays != null) rig.server.fromBob(await rig.bobSays(bobSays));
  await t.pumpWidget(UncontrolledProviderScope(
    container: rig.container,
    child: MaterialApp(theme: AppTheme.light(), home: ChatScreen(convId: conv, isGroup: group)),
  ));
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  return rig;
}

Future<void> _openMenu(WidgetTester t) async {
  await t.tap(find.byKey(const Key('chat_menu')));
  await t.pumpAndSettle();
}

/// The rows of the open menu, top to bottom.
List<String> _rows(WidgetTester t) => [
      for (final w in t.widgetList(find.byWidgetPredicate((w) => w is PopupMenuItem)))
        ((w as PopupMenuItem).child! as Text).data!,
    ];

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
}

void main() {
  const common = ['Search in chat', 'Starred messages', 'Photos and videos', 'Chat theme', 'Play a game', 'Disappearing messages'];

  testWidgets('an empty group chat does not say only two people can read it', (t) async {
    await _open(t, _conv(group: true, peerRef: null), group: true);
    expect(find.textContaining('two of you'), findsNothing);
    expect(find.textContaining('Only members of this group can read them'), findsOneWidget);
    await _end(t);
  });

  testWidgets('an empty one-to-one chat still says it is just the two of you', (t) async {
    await _open(t, _conv());
    expect(find.textContaining('Only the two of you can read them'), findsOneWidget);
    await _end(t);
  });

  group('the rows, by kind of conversation', () {
    testWidgets('someone shown in full', (t) async {
      await _open(t, _conv());
      await _openMenu(t);
      expect(_rows(t), ['Send a gift', 'Verify security', ...common, 'Delete conversation', 'Unmatch', 'Block', 'Share my date plan', 'Report']);
      await _end(t);
    });

    testWidgets('an anonymous match adds Reveal myself first', (t) async {
      await _open(t, _conv(anonymous: true));
      await _openMenu(t);
      expect(_rows(t), ['Reveal myself', 'Send a gift', 'Verify security', ...common, 'Delete conversation', 'Unmatch', 'Block', 'Share my date plan', 'Report']);
      await _end(t);
    });

    testWidgets('a Random pairing has no gift', (t) async {
      await _open(t, _conv(anonymous: true, peerRef: 'pairing:abc', randomEnds: DateTime.now().add(const Duration(hours: 1))));
      await _openMenu(t);
      expect(_rows(t), ['Reveal myself', 'Verify security', ...common, 'Delete conversation', 'Unmatch', 'Block', 'Share my date plan', 'Report']);
      await _end(t);
    });

    testWidgets('a group chat has its games and no person-to-person rows, and no security code', (t) async {
      await _open(t, _conv(group: true, peerRef: null), group: true);
      await _openMenu(t);
      expect(_rows(t), [
        ...common,
        'Icebreaker ideas',
        'Play Truth or Dare',
        'Play Most likely to',
        'Play Would you rather',
        'Ask Wingman for a reply',
        'Delete conversation',
      ]);
      expect(find.text('Verify security'), findsNothing);
      await _end(t);
    });

    testWidgets('with nobody to block or report, those rows are not there', (t) async {
      await _open(t, _conv(peerRef: null));
      await _openMenu(t);
      expect(_rows(t), ['Verify security', ...common, 'Delete conversation', 'Unmatch', 'Share my date plan']);
      await _end(t);
    });
  });

  group('what the rows are called for the tests and the screen reader', () {
    testWidgets('the rows other tests reach for keep their keys', (t) async {
      await _open(t, _conv());
      await _openMenu(t);
      for (final k in ['menu_search', 'menu_starred', 'menu_gallery', 'menu_theme', 'menu_plan']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      await _end(t);
    });

    testWidgets('the group rows keep theirs', (t) async {
      await _open(t, _conv(group: true, peerRef: null), group: true);
      await _openMenu(t);
      for (final k in ['play_party', 'play_mlt', 'play_wyr', 'ask_wingman']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      await _end(t);
    });
  });

  group('what a row does', () {
    testWidgets('Delete conversation asks before deleting for everyone', (t) async {
      await _open(t, _conv());
      await _openMenu(t);
      await t.tap(find.text('Delete conversation'));
      await t.pumpAndSettle();
      expect(find.text('Delete this conversation for everyone?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await _end(t);
    });

    testWidgets('Unmatch asks, and says both of you lose the chat', (t) async {
      await _open(t, _conv());
      await _openMenu(t);
      await t.tap(find.text('Unmatch'));
      await t.pumpAndSettle();
      expect(find.text('Unmatch? The chat will be removed for both of you.'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await _end(t);
    });

    testWidgets('Block asks first', (t) async {
      await _open(t, _conv());
      await _openMenu(t);
      await t.tap(find.text('Block'));
      await t.pumpAndSettle();
      expect(find.text('Block this person? You will not see each other again.'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await _end(t);
    });

    testWidgets('Disappearing messages opens the timer choices', (t) async {
      await _open(t, _conv());
      await _openMenu(t);
      await t.tap(find.text('Disappearing messages'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet).evaluate().isNotEmpty || find.byType(AlertDialog).evaluate().isNotEmpty || find.byType(SimpleDialog).evaluate().isNotEmpty, isTrue);
      await _end(t);
    });

    testWidgets('Chat theme opens the wallpaper choices', (t) async {
      await _open(t, _conv());
      await _openMenu(t);
      await t.tap(find.byKey(const Key('menu_theme')));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await _end(t);
    });
  });

  group('the scam warning reaches the same actions as the menu', () {
    testWidgets('it shows when the other person asks for money, in a one-to-one chat', (t) async {
      await _open(t, _conv(), bobSays: 'send me a gift card');
      expect(find.byKey(const Key('risk_banner')), findsOneWidget);
      await _end(t);
    });

    testWidgets('it does not show in a group chat', (t) async {
      await _open(t, _conv(group: true, peerRef: null), group: true, bobSays: 'send me a gift card');
      expect(find.byKey(const Key('risk_banner')), findsNothing);
      await _end(t);
    });

    testWidgets('its Report button asks why', (t) async {
      await _open(t, _conv(), bobSays: 'send me a gift card');
      await t.tap(find.byKey(const Key('risk_report')));
      await t.pumpAndSettle();
      expect(find.text('Report this person'), findsOneWidget);
      expect(find.text('Block this person? You will not see each other again.'), findsNothing);
      await t.tap(find.text('Scam'));
      await t.pumpAndSettle();
      await _end(t);
    });

    testWidgets('its Block button asks first', (t) async {
      await _open(t, _conv(), bobSays: 'send me a gift card');
      await t.tap(find.byKey(const Key('risk_block')));
      await t.pumpAndSettle();
      expect(find.text('Block this person? You will not see each other again.'), findsOneWidget);
      expect(find.text('Report this person'), findsNothing);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await _end(t);
    });
  });
}
