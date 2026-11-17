import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/widgets/attach_sheet.dart';
import 'package:connectme/features/chat/widgets/emoji_panel.dart';
import 'package:connectme/features/chat/widgets/message_bubble.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage _msg({bool mine = false, MsgKind kind = MsgKind.image, bool viewOnce = true, DateTime? openedAt, String text = ''}) =>
    ChatMessage(id: 'm1', fromMe: mine, kind: kind, createdAt: DateTime(2026, 1, 1, 9, 5), viewOnce: viewOnce, openedAt: openedAt, text: text);

Future<void> _pump(WidgetTester t, ChatMessage m, {void Function(ChatMessage)? onOpen}) =>
    t.pumpWidget(MaterialApp(home: Scaffold(body: MessageBubble(message: m, onOpenMedia: onOpen))));

void main() {
  voiceTileTests();
  group('view-once bubbles', () {
    testWidgets('the recipient sees a tile they can tap, and it opens the media', (t) async {
      ChatMessage? opened;
      await _pump(t, _msg(), onOpen: (m) => opened = m);
      expect(find.text('Tap to view'), findsOneWidget);
      await t.tap(find.byKey(const Key('view_once_tile')));
      expect(opened?.id, 'm1');
    });

    testWidgets('the sender sees that it has not been opened and cannot open it', (t) async {
      await _pump(t, _msg(mine: true), onOpen: (_) => fail('the sender must not be able to open it'));
      expect(find.text('Not opened yet'), findsOneWidget);
      expect(find.byKey(const Key('view_once_tile')), findsNothing);
    });

    testWidgets('after it was opened both sides see only that fact', (t) async {
      for (final mine in [true, false]) {
        await _pump(t, _msg(mine: mine, openedAt: DateTime(2026, 1, 1, 9, 6)), onOpen: (_) => fail('opened media must not open again'));
        expect(find.text('Opened'), findsOneWidget);
        expect(find.byKey(const Key('view_once_tile')), findsNothing);
      }
    });

    testWidgets('a view-once video says Video, not Photo', (t) async {
      await _pump(t, _msg(kind: MsgKind.video));
      expect(find.text('Video'), findsOneWidget);
    });

    testWidgets('a message still sending cannot be opened', (t) async {
      await _pump(t, ChatMessage(id: 'tmp-1', fromMe: false, kind: MsgKind.image, createdAt: DateTime(2026), viewOnce: true, pending: true), onOpen: (_) => fail('pending'));
      expect(find.byKey(const Key('view_once_tile')), findsNothing);
    });
  });

  testWidgets('a normal video shows its length and opens on tap', (t) async {
    ChatMessage? opened;
    await _pump(t, _msg(kind: MsgKind.video, viewOnce: false, text: '75'), onOpen: (m) => opened = m);
    expect(find.text('1:15'), findsOneWidget);
    await t.tap(find.byKey(const Key('video_tile')));
    expect(opened?.kind, MsgKind.video);
  });

  group('emoji panel', () {
    testWidgets('tapping an emoji inserts it at the cursor, and backspace removes a whole emoji', (t) async {
      final c = TextEditingController(text: 'hi there');
      c.selection = const TextSelection.collapsed(offset: 2);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: EmojiPanel(onPick: (e) => insertAtCursor(c, e), onBackspace: () => backspaceAtCursor(c))),
      ));
      await t.tap(find.byKey(const Key('emoji_😀')));
      expect(c.text, 'hi😀 there');
      expect(c.selection.baseOffset, 4, reason: 'the cursor sits after the emoji');
      await t.tap(find.byKey(const Key('emoji_backspace')));
      expect(c.text, 'hi there');
      expect(c.selection.baseOffset, 2);
    });

    testWidgets('categories switch and recently used emoji come first next time', (t) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: EmojiPanel(onPick: (_) {}, onBackspace: () {}))));
      await t.tap(find.byKey(const Key('emoji_tab_Love')));
      await t.pump();
      expect(find.byKey(const Key('emoji_💕')), findsOneWidget);
      await t.tap(find.byKey(const Key('emoji_💕')));
      await t.pumpWidget(MaterialApp(home: Scaffold(body: EmojiPanel(onPick: (_) {}, onBackspace: () {}))));
      expect(find.byKey(const Key('emoji_tab_Recent')), findsOneWidget);
    });

    test('backspace on an empty box or at the start does nothing', () {
      final c = TextEditingController();
      backspaceAtCursor(c);
      expect(c.text, '');
      final d = TextEditingController(text: 'ab')..selection = const TextSelection.collapsed(offset: 0);
      backspaceAtCursor(d);
      expect(d.text, 'ab');
    });

    test('a selection is replaced by the emoji', () {
      final c = TextEditingController(text: 'hello')..selection = const TextSelection(baseOffset: 1, extentOffset: 4);
      insertAtCursor(c, '🙂');
      expect(c.text, 'h🙂o');
    });
  });

  group('attach sheet', () {
    Future<AttachChoice?> open(WidgetTester t, {required bool canViewOnce, required Future<void> Function() act}) async {
      AttachChoice? result;
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(onPressed: () async => result = await showAttachSheet(c, canViewOnce: canViewOnce), child: const Text('open')),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await act();
      await t.pumpAndSettle();
      return result;
    }

    testWidgets('picking a photo returns it as a normal photo', (t) async {
      final r = await open(t, canViewOnce: true, act: () => t.tap(find.byKey(const Key('attach_photo'))));
      expect(r?.kind, AttachKind.photo);
      expect(r?.viewOnce, isFalse);
    });

    testWidgets('the view once switch applies to the chosen video', (t) async {
      final r = await open(t, canViewOnce: true, act: () async {
        await t.tap(find.byKey(const Key('attach_view_once')));
        await t.pump();
        await t.tap(find.byKey(const Key('attach_recordVideo')));
      });
      expect(r?.kind, AttachKind.recordVideo);
      expect(r?.viewOnce, isTrue);
    });

    testWidgets('group chats do not offer view once', (t) async {
      await open(t, canViewOnce: false, act: () async {
        expect(find.byKey(const Key('attach_view_once')), findsNothing);
        await t.tap(find.byKey(const Key('attach_video')));
      });
    });
  });
}

void voiceTileTests() {
  testWidgets('a view-once voice note is a tile that opens, not a player', (t) async {
    ChatMessage? opened;
    final m = ChatMessage(id: 'v1', fromMe: false, kind: MsgKind.voice, createdAt: DateTime(2026), viewOnce: true, mediaKey: 'k', text: '5');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: MessageBubble(message: m, onOpenMedia: (x) => opened = x))));
    expect(find.text('Voice note'), findsOneWidget);
    await t.tap(find.byKey(const Key('view_once_tile')));
    expect(opened?.id, 'v1');
  });
}
