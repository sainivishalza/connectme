import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/chat/screens/chat_screen.dart';
import 'package:connectme/shared/widgets/avatar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

/// Opens the chat with [count] messages from Bob already in it, the newest [daysAgoOldest] days old at most.
Future<Rig> _openWith(WidgetTester t, {int count = 0, bool oldFirst = false, Size size = const Size(393, 700), double textScale = 1, ThemeData? theme, bool group = false, bool reduceMotion = false}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final rig = await Rig.create();
  addTearDown(rig.container.dispose);
  final now = DateTime.now();
  for (var i = 0; i < count; i++) {
    final at = oldFirst && i == 0 ? now.subtract(const Duration(days: 40)) : now.subtract(Duration(minutes: count - i));
    rig.server.fromBob(await rig.bobSays('message number $i'), at: at);
  }
  await t.pumpWidget(UncontrolledProviderScope(
    container: rig.container,
    child: MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: reduceMotion), child: w!),
      home: ChatScreen(convId: conv, isGroup: group),
    ),
  ));
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  return rig;
}

void screenTest(String name, Future<void> Function(WidgetTester t) body) => testWidgets(name, (t) async {
      await body(t);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });

void main() {
  group('day label', () {
    const l = DefaultMaterialLocalizations();
    final now = DateTime(2026, 11, 9, 15);

    test('today and yesterday are named', () {
      expect(dayLabelText(DateTime(2026, 11, 9, 1), now, l), 'Today');
      expect(dayLabelText(DateTime(2026, 11, 8, 23), now, l), 'Yesterday');
    });

    test('an older day is written with its month name, so 3 Nov can never be read as 11 Mar', () {
      final text = dayLabelText(DateTime(2026, 11, 3), now, l);
      expect(text, contains('Nov'));
      expect(text, contains('3'));
      expect(text, isNot(contains('3/11')));
      expect(text, isNot(contains('11/3')));
    });

    test('a day in another year carries the year; one this year does not', () {
      expect(dayLabelText(DateTime(2025, 12, 24), now, l), contains('2025'));
      expect(dayLabelText(DateTime(2026, 3, 2), now, l), isNot(contains('2026')));
    });
  });

  group('jump to latest', () {
    screenTest('is hidden while you are at the newest message', (t) async {
      await _openWith(t, count: 12, size: const Size(393, 440));
      expect(find.byKey(const Key('jump_latest')), findsNothing);
    });

    screenTest('appears once you scroll up, and takes you back to the newest message', (t) async {
      await _openWith(t, count: 12, size: const Size(393, 440));
      await t.drag(find.byType(ListView).first, const Offset(0, 900));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('jump_latest')), findsOneWidget);
      await t.tap(find.byKey(const Key('jump_latest')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('jump_latest')), findsNothing);
      expect(find.text('message number 11'), findsOneWidget);
    });

    screenTest('is a full-size tap target', (t) async {
      await _openWith(t, count: 12, size: const Size(393, 440));
      await t.drag(find.byType(ListView).first, const Offset(0, 900));
      await t.pump(const Duration(milliseconds: 400));
      final size = t.getSize(find.byKey(const Key('jump_latest')));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    });

    screenTest('does not cover the message field', (t) async {
      await _openWith(t, count: 12, size: const Size(393, 440));
      await t.drag(find.byType(ListView).first, const Offset(0, 900));
      await t.pump(const Duration(milliseconds: 400));
      final jump = t.getRect(find.byKey(const Key('jump_latest')));
      final pill = t.getRect(find.byKey(const Key('composer_pill')));
      expect(jump.overlaps(pill), isFalse);
    });
  });

  group('header', () {
    screenTest('shows who you are talking to as a face as well as a name', (t) async {
      await _openWith(t);
      expect(find.byKey(const Key('chat_avatar')), findsOneWidget);
      expect(t.widget(find.byKey(const Key('chat_avatar'))), isA<Avatar>());
      expect(find.text('Bob'), findsWidgets);
    });

    screenTest('still fits at the largest text size on a small phone, light and dark', (t) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await _openWith(t, size: const Size(320, 640), textScale: 2.4, theme: theme);
        expect(t.takeException(), isNull);
        expect(find.byKey(const Key('chat_avatar')), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      }
    });
  });

  group('more header and motion', () {
    screenTest('a group chat shows the group icon', (t) async {
      await _openWith(t, group: true);
      expect(find.descendant(of: find.byKey(const Key('chat_avatar')), matching: find.byIcon(Icons.groups)), findsOneWidget);
    });

    screenTest('with reduced motion the jump to latest is immediate', (t) async {
      await _openWith(t, count: 12, size: const Size(393, 440), reduceMotion: true);
      final list = find.byType(ListView).first;
      await t.drag(list, const Offset(0, 900));
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.byKey(const Key('jump_latest')));
      await t.pump(); // one frame, no waiting for an animation
      final pos = t.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first).position;
      expect(pos.pixels, 0);
    });
  });

  group('older day in the thread', () {
    screenTest('is labelled with a month name', (t) async {
      await _openWith(t, count: 3, oldFirst: true);
      final labels = [for (final w in t.widgetList<Text>(find.byKey(const Key('day_label')))) w.data ?? ''];
      expect(labels.length, 2);
      expect(labels, contains('Today'));
      final old = labels.firstWhere((s) => s != 'Today');
      expect(old, matches(RegExp(r'[A-Za-z]{3}')));
      expect(old, isNot(contains('/')));
    });
  });
}
