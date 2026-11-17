import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/widgets/message_bubble.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage _m(String id, {bool mine = true, DateTime? at, MsgKind kind = MsgKind.text, String text = 'hello'}) =>
    ChatMessage(id: id, fromMe: mine, kind: kind, text: text, createdAt: at ?? DateTime(2026, 1, 1, 12, 0));

final _noon = DateTime(2026, 1, 1, 12, 0);

/// The bubble's own box: the container that has rounded corners.
Container _box(WidgetTester t) => t.widgetList<Container>(find.descendant(of: find.byType(MessageBubble), matching: find.byType(Container))).firstWhere(
      (c) => c.decoration is BoxDecoration && (c.decoration as BoxDecoration).borderRadius != null,
    );

BorderRadius _radius(WidgetTester t) => (_box(t).decoration as BoxDecoration).borderRadius! as BorderRadius;

Future<void> _show(WidgetTester t, MessageBubble b, {Size size = const Size(400, 800), double scale = 1, ThemeData? theme}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: theme ?? AppTheme.light(),
    builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
    home: Scaffold(body: b),
  ));
}

void main() {
  group('what counts as one run of messages', () {
    test('the same person within three minutes', () {
      expect(MessageBubble.sameRun(_m('a', at: _noon), _m('b', at: _noon.add(const Duration(minutes: 2, seconds: 59)))), isTrue);
    });

    test('three minutes or more starts a new run', () {
      expect(MessageBubble.sameRun(_m('a', at: _noon), _m('b', at: _noon.add(const Duration(minutes: 3)))), isFalse);
      expect(MessageBubble.sameRun(_m('a', at: _noon), _m('b', at: _noon.add(const Duration(hours: 1)))), isFalse);
    });

    test('another person always starts a new run', () {
      expect(MessageBubble.sameRun(_m('a', mine: true), _m('b', mine: false)), isFalse);
    });

    test('a new day starts a new run, even a minute later', () {
      expect(MessageBubble.sameRun(_m('a', at: DateTime(2026, 1, 1, 23, 59, 30)), _m('b', at: DateTime(2026, 1, 2, 0, 0, 20))), isFalse);
    });

    test('it does not matter which of the two is asked first', () {
      final a = _m('a', at: _noon), b = _m('b', at: _noon.add(const Duration(minutes: 1)));
      expect(MessageBubble.sameRun(a, b), MessageBubble.sameRun(b, a));
    });

    test('a reaction or unsend notice is not a bubble, so it does not join anything', () {
      expect(MessageBubble.sameRun(_m('a'), _m('c', kind: MsgKind.control)), isFalse);
      expect(MessageBubble.sameRun(_m('c', kind: MsgKind.control), _m('a')), isFalse);
    });
  });

  group('how a bubble looks in a run', () {
    testWidgets('on its own it is fully rounded, with the small foot corner on its own side', (t) async {
      await _show(t, MessageBubble(message: _m('a', mine: true)));
      var r = _radius(t);
      expect((r.topLeft.x, r.topRight.x, r.bottomLeft.x, r.bottomRight.x), (22, 22, 22, 6));
      await _show(t, MessageBubble(message: _m('a', mine: false)));
      r = _radius(t);
      expect((r.topLeft.x, r.topRight.x, r.bottomLeft.x, r.bottomRight.x), (22, 22, 6, 22));
    });

    testWidgets('joined to the one before, the top corner on its own side tightens (mine)', (t) async {
      await _show(t, MessageBubble(message: _m('a', mine: true), joinsPrevious: true));
      final r = _radius(t);
      expect(r.topRight.x, 6);
      expect(r.topLeft.x, 22);
    });

    testWidgets('joined to the one before, the top corner on its own side tightens (theirs)', (t) async {
      await _show(t, MessageBubble(message: _m('a', mine: false), joinsPrevious: true));
      final r = _radius(t);
      expect(r.topLeft.x, 6);
      expect(r.topRight.x, 22);
    });

    testWidgets('bubbles in a run sit closer than bubbles that start one', (t) async {
      await _show(t, MessageBubble(message: _m('x'), joinsPrevious: false, joinsNext: false));
      final apart = _box(t).margin! as EdgeInsets;
      await _show(t, MessageBubble(message: _m('x'), joinsPrevious: true, joinsNext: true));
      final close = _box(t).margin! as EdgeInsets;
      expect(close.top, lessThan(apart.top));
      expect(close.bottom, lessThan(apart.bottom));
    });

    testWidgets('only the join is tightened: the top of the first bubble keeps its space, the bottom of the last too', (t) async {
      await _show(t, MessageBubble(message: _m('x'), joinsNext: true));
      var m = _box(t).margin! as EdgeInsets;
      expect(m.top, greaterThan(m.bottom), reason: 'first of a run: room above, little below');
      await _show(t, MessageBubble(message: _m('x'), joinsPrevious: true));
      m = _box(t).margin! as EdgeInsets;
      expect(m.bottom, greaterThan(m.top), reason: 'last of a run: little above, room below');
    });
  });

  group('a short conversation on your phone', () {
    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      for (final scale in [1.15, 2.4]) {
        testWidgets('renders without overflow ($name, ${scale}x)', (t) async {
          t.view.physicalSize = const Size(320, 704);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          final msgs = [
            _m('1', mine: false, at: _noon, text: 'Hi, how was your weekend? Anything planned for the evening?'),
            _m('2', mine: false, at: _noon.add(const Duration(seconds: 20)), text: 'A very long unbroken word: ${'x' * 60}'),
            _m('3', mine: true, at: _noon.add(const Duration(minutes: 1)), text: 'Good thanks!'),
            _m('4', mine: true, at: _noon.add(const Duration(minutes: 1, seconds: 10)), text: 'Dinner somewhere?'),
          ];
          await t.pumpWidget(MaterialApp(
            theme: theme,
            builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
            home: Scaffold(
              body: ListView(children: [
                for (var i = 0; i < msgs.length; i++)
                  MessageBubble(
                    message: msgs[i],
                    joinsPrevious: i > 0 && MessageBubble.sameRun(msgs[i - 1], msgs[i]),
                    joinsNext: i < msgs.length - 1 && MessageBubble.sameRun(msgs[i], msgs[i + 1]),
                  ),
              ]),
            ),
          ));
          await t.pump();
          expect(t.takeException(), isNull);
          expect(find.byType(MessageBubble), findsWidgets, reason: 'the list builds what fits');
        });
      }
    }
  });
}
