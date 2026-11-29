import 'package:connectme/core/router/app_shell.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/widgets/deck_actions.dart';
import 'package:connectme/features/discovery/widgets/swipe_stack.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the tab bar and conversations', () {
    test('a conversation is full-screen, every other page keeps the bar', () {
      expect(AppShell.inConversation('/chats/9f3a'), isTrue);
      expect(AppShell.inConversation('/chats/9f3a-1'), isTrue);
      for (final p in ['/chats', '/chats/', '/discover', '/profile', '/groups', '/chats/9f3a/extra', '/settings/chat-privacy']) {
        expect(AppShell.inConversation(p), isFalse, reason: p);
      }
    });
  });

  group('the deck buttons', () {
    Future<void> pump(WidgetTester t, ThemeData theme) => t.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(body: DeckActions(onRewind: () {}, onPass: () {}, onSuperLike: () {}, onLike: () {})),
        ));

    testWidgets('use the theme, not stray gold and blue', (t) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await pump(t, theme);
        await t.pump(const Duration(seconds: 1));
        final s = theme.colorScheme;
        Color iconColor(String key) => t.widget<IconButton>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(IconButton))).color!;
        expect(iconColor('rewind'), s.onSurfaceVariant);
        expect(iconColor('superlike'), s.onSurface);
        expect(iconColor('pass'), s.onSurfaceVariant); // passing is a choice, not an error
      }
    });

    testWidgets('all four are still there and can be pressed', (t) async {
      final pressed = <String>[];
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: DeckActions(
            onRewind: () => pressed.add('rewind'),
            onPass: () => pressed.add('pass'),
            onSuperLike: () => pressed.add('super'),
            onLike: () => pressed.add('like'),
          ),
        ),
      ));
      for (final k in ['rewind', 'pass', 'superlike', 'like']) {
        await t.tap(find.byKey(Key(k)));
      }
      expect(pressed, ['rewind', 'pass', 'super', 'like']);
    });
  });

  group('the card stack', () {
    testWidgets('the next card visibly peeks out below the top one', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 500,
            child: SwipeStack<int>(
              items: const [1, 2, 3],
              keyOf: (i) => i,
              cardBuilder: (c, i, p) => Container(key: Key('card$i'), color: Colors.primaries[i]),
              onSwipe: (_, _) async => true,
            ),
          ),
        ),
      ));
      final top = t.getBottomLeft(find.byKey(const Key('card1'))).dy;
      final next = t.getBottomLeft(find.byKey(const Key('card2'))).dy;
      final third = t.getBottomLeft(find.byKey(const Key('card3'))).dy;
      expect(next - top, greaterThanOrEqualTo(8), reason: 'a sliver of one pixel looks like a glitch; this should read as a card');
      expect(third - next, greaterThanOrEqualTo(8));
      // and the cards behind stay inside the space they were given
      expect(third, lessThanOrEqualTo(t.getBottomLeft(find.byType(SwipeStack<int>)).dy + 1));
    });
  });
}
