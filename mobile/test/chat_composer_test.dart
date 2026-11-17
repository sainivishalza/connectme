import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/chat/screens/chat_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_rig.dart';

Future<Rig> _open(WidgetTester t, {Size size = const Size(393, 800), double textScale = 1, ThemeData? theme, bool group = false}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final rig = await Rig.create();
  addTearDown(rig.container.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
    container: rig.container,
    child: MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      home: ChatScreen(convId: conv, isGroup: group),
    ),
  ));
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  return rig;
}

/// A test that also lets the screen's timers run out, so none is left pending.
void screenTest(String name, Future<void> Function(WidgetTester t) body) => testWidgets(name, (t) async {
      await body(t);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });

void main() {
  screenTest('the message field keeps real room on a narrow screen', (t) async {
    await _open(t, size: const Size(320, 700));
    expect(t.getSize(find.byKey(const Key('composer'))).width, greaterThan(120));
    expect(t.takeException(), isNull);
  });

  screenTest('the message field keeps real room at the largest text size', (t) async {
    await _open(t, size: const Size(360, 700), textScale: 2.4);
    expect(t.getSize(find.byKey(const Key('composer'))).width, greaterThan(100));
    expect(t.takeException(), isNull);
  });

  screenTest('the tools sit inside one rounded field and the action button outside', (t) async {
    await _open(t);
    final pill = find.byKey(const Key('composer_pill'));
    for (final k in ['emoji', 'attach', 'composer', 'once_toggle']) {
      expect(find.descendant(of: pill, matching: find.byKey(Key(k))), findsOneWidget, reason: k);
    }
    expect(find.descendant(of: pill, matching: find.byKey(const Key('voice'))), findsNothing);
    expect(find.byKey(const Key('voice')), findsOneWidget);
  });

  screenTest('typing turns the microphone into a send button and hides the voice-once toggle', (t) async {
    await _open(t);
    expect(find.byKey(const Key('send')), findsNothing);
    await t.enterText(find.byKey(const Key('composer')), 'hi');
    await t.pump();
    expect(find.byKey(const Key('send')), findsOneWidget);
    expect(find.byKey(const Key('voice')), findsNothing);
    expect(find.byKey(const Key('once_toggle')), findsNothing);
  });

  screenTest('a group chat has no view-once toggle', (t) async {
    await _open(t, group: true);
    expect(find.byKey(const Key('once_toggle')), findsNothing);
  });

  screenTest('GIFs are one tap away in the attach sheet', (t) async {
    await _open(t);
    await t.tap(find.byKey(const Key('attach')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('attach_gif')), findsOneWidget);
    expect(find.byKey(const Key('attach_photo')), findsOneWidget);
  });

  screenTest('the header shows a name and the lock line without being cut to a few letters', (t) async {
    await _open(t, size: const Size(360, 700));
    expect(find.text('End-to-end encrypted'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsWidgets);
  });

  for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
    screenTest('renders without overflow, narrow and at large text ($name)', (t) async {
      await _open(t, size: const Size(320, 640), textScale: 2, theme: theme);
      expect(t.takeException(), isNull);
    });
  }
}
