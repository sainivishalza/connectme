import 'dart:convert';
import 'dart:typed_data';

import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/crypto/secret_store.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/data/chat_stars.dart';
import 'package:connectme/features/chat/screens/media_gallery_screen.dart';
import 'package:connectme/features/chat/screens/starred_screen.dart';
import 'package:connectme/features/chat/widgets/message_bubble.dart';
import 'package:connectme/features/chat/widgets/message_menu.dart';
import 'package:connectme/shared/widgets/states.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

// A real 1x1 image, so the grid has something it can decode.
final _png = Uint8List.fromList(base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));

ChatMessage _m(String id, MsgKind kind, {bool viewOnce = false, String? mediaId = 'm', String? key = 'k', String text = ''}) =>
    ChatMessage(id: id, fromMe: false, kind: kind, createdAt: DateTime(2026, 1, 1), viewOnce: viewOnce, mediaId: mediaId, mediaKey: key, text: text);

void main() {
  group('stars', () {
    test('a star is private to the chat, can be taken off, and survives a restart', () async {
      final store = MemorySecretStore();
      final c = ProviderContainer(overrides: [secretStoreProvider.overrideWithValue(store)]);
      expect(await c.read(chatStarsProvider('a').notifier).toggle('m1'), isTrue);
      expect(await c.read(chatStarsProvider('a').notifier).toggle('m2'), isTrue);
      expect(await c.read(chatStarsProvider('b').future), isEmpty);
      expect(await c.read(chatStarsProvider('a').notifier).toggle('m1'), isFalse);
      c.dispose();

      final again = ProviderContainer(overrides: [secretStoreProvider.overrideWithValue(store)]);
      addTearDown(again.dispose);
      expect(await again.read(chatStarsProvider('a').future), {'m2'});
      await again.read(chatStarsProvider('a').notifier).toggle('m2');
      expect(store.data.containsKey('chat.stars.a'), isFalse, reason: 'no stars, nothing stored');
    });

    test('there is a limit, and the oldest star goes first', () async {
      final c = ProviderContainer(overrides: [secretStoreProvider.overrideWithValue(MemorySecretStore())]);
      addTearDown(c.dispose);
      final n = c.read(chatStarsProvider('a').notifier);
      for (var i = 0; i < ChatStars.maxStars + 3; i++) {
        await n.toggle('id${i.toString().padLeft(4, '0')}');
      }
      final s = c.read(chatStarsProvider('a')).value!;
      expect(s, hasLength(ChatStars.maxStars));
      expect(s.contains('id0000'), isFalse);
      expect(s.contains('id0502'), isTrue);
    });

    testWidgets('a starred message shows a star, and the menu offers Star or Remove star', (t) async {
      final m = ChatMessage(id: 'a', fromMe: true, kind: MsgKind.text, createdAt: DateTime(2026), text: 'hi');
      await t.pumpWidget(MaterialApp(home: Scaffold(body: MessageBubble(message: m, starred: true))));
      expect(find.byKey(const Key('star_mark')), findsOneWidget);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: MessageBubble(message: m))));
      expect(find.byKey(const Key('star_mark')), findsNothing);

      for (final (starred, label) in [(false, 'Star'), (true, 'Remove star')]) {
        MessageAction? r;
        await t.pumpWidget(MaterialApp(
          home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () async => r = await showMessageMenu(c, m, starred: starred), child: const Text('menu')))),
        ));
        await t.tap(find.text('menu'));
        await t.pumpAndSettle();
        expect(find.text(label), findsOneWidget);
        await t.tap(find.byKey(const Key('menu_star')));
        await t.pumpAndSettle();
        expect(r, isA<StarAction>());
      }
    });

    testWidgets('the starred list shows only starred messages, newest first, and jumps back on tap', (t) async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await rig.ctrl.sendText('first');
      await rig.ctrl.sendText('second');
      await rig.ctrl.sendText('third');
      final ids = rig.state.messages.map((m) => m.id).toList();
      await rig.container.read(chatStarsProvider(conv).notifier).toggle(ids[0]);
      await rig.container.read(chatStarsProvider(conv).notifier).toggle(ids[2]);

      String? jumped;
      await t.pumpWidget(UncontrolledProviderScope(
        container: rig.container,
        child: MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () async => jumped = await Navigator.of(c).push<String>(MaterialPageRoute(builder: (_) => const StarredScreen(convId: conv))),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text('second'), findsNothing);
      final shown = [for (final w in t.widgetList<ListTile>(find.byType(ListTile))) (w.title as Text).data];
      expect(shown, ['third', 'first']);
      final star = t.widget<Icon>(find.descendant(of: find.byKey(Key('starred_${ids[2]}')), matching: find.byIcon(Icons.star)));
      expect(star.color, Theme.of(t.element(find.byType(StarredScreen))).colorScheme.tertiary, reason: 'the star wears the theme gold, not a hard-coded colour');

      await t.tap(find.byKey(Key('unstar_${ids[2]}')));
      await t.pumpAndSettle();
      expect(find.text('third'), findsNothing);
      await t.tap(find.byKey(Key('starred_${ids[0]}')));
      await t.pumpAndSettle();
      expect(jumped, ids[0]);
    });

    testWidgets('with no stars it says how to add one', (t) async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await t.pumpWidget(UncontrolledProviderScope(container: rig.container, child: const MaterialApp(home: StarredScreen(convId: conv))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('starred_empty')), findsOneWidget);
      expect(t.widget(find.byKey(const Key('starred_empty'))), isA<EmptyState>(), reason: 'the shared empty state, like every other screen');
      expect(find.text('Nothing starred yet'), findsOneWidget);
    });
  });

  group('photos and videos', () {
    test('the gallery holds normal photos or videos, newest first, and never view-once or unopenable ones', () {
      final all = [
        _m('1', MsgKind.image),
        _m('2', MsgKind.image, viewOnce: true),
        _m('3', MsgKind.image, key: null),
        _m('4', MsgKind.voice),
        _m('5', MsgKind.image),
        _m('6', MsgKind.video),
        _m('7', MsgKind.image, mediaId: null),
      ];
      expect(MediaGalleryScreen.galleryOf(all, MsgKind.image).map((m) => m.id), ['5', '1']);
      expect(MediaGalleryScreen.galleryOf(all, MsgKind.video).map((m) => m.id), ['6']);
    });

    testWidgets('the screen counts photos and videos', (t) async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await rig.ctrl.sendImage(_png);
      await rig.ctrl.sendImage(_png, viewOnce: true); // must not appear
      await rig.ctrl.sendVideo(Uint8List.fromList(List.filled(300, 7)), seconds: 65);
      await rig.ctrl.sendText('just words');

      await t.pumpWidget(UncontrolledProviderScope(container: rig.container, child: const MaterialApp(home: MediaGalleryScreen(convId: conv))));
      await t.pumpAndSettle();
      expect(find.text('Photos (1)'), findsOneWidget);
      expect(find.text('Videos (1)'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);

      await t.tap(find.byKey(const Key('tab_videos')));
      await t.pumpAndSettle();
      expect(find.text('1:05'), findsOneWidget);
    });

    testWidgets('an empty chat says so on both tabs', (t) async {
      final rig = await Rig.create();
      addTearDown(rig.container.dispose);
      await rig.load();
      await t.pumpWidget(UncontrolledProviderScope(container: rig.container, child: const MaterialApp(home: MediaGalleryScreen(convId: conv))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('gallery_empty_photos')), findsOneWidget);
      await t.tap(find.byKey(const Key('tab_videos')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('gallery_empty_videos')), findsOneWidget);
    });
  });
}
