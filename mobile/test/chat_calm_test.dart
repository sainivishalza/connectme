// The chat stays quiet: neutral banners, upright labels, one accent for the one
// thing to press, and list lines that do not repeat the name.
import 'dart:io';

import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/data/chat_repository.dart';
import 'package:connectme/features/chat/screens/chat_screen.dart';
import 'package:connectme/features/chat/widgets/message_bubble.dart';
import 'package:connectme/features/chat/widgets/reveal_timer_banner.dart';
import 'package:connectme/features/chat/widgets/voice_step_banner.dart';
import 'package:connectme/core/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Conversation _anon() => Conversation(
      id: 'a',
      title: 'Anonymous',
      subtitle: '',
      isGroup: false,
      anonymous: true,
      voiceStep: VoiceStepInfo.fromJson(const {}),
      theirOpeningNote: 'Loved your answer',
    );

Future<void> _pump(WidgetTester t, Widget child) async {
  await t.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.light(), home: Scaffold(body: child))));
}

void _allUpright(WidgetTester t) {
  var read = 0;
  for (final w in t.widgetList<RichText>(find.byType(RichText))) {
    w.text.visitChildren((span) {
      read++;
      expect(span.style?.fontStyle, isNot(FontStyle.italic), reason: span.toPlainText());
      return true;
    });
  }
  expect(read, greaterThan(0));
}

void main() {
  testWidgets('forwarded and edited labels are upright', (t) async {
    final m = ChatMessage(id: 'b1', fromMe: false, kind: MsgKind.text, text: 'See you at eight', createdAt: DateTime(2026, 11, 1, 20), forwarded: true);
    await _pump(t, MessageBubble(message: m.copyWith(edited: true)));
    expect(find.text('Forwarded'), findsOneWidget);
    expect(find.text('edited'), findsOneWidget);
    _allUpright(t);
  });

  testWidgets('opening notes are upright, on a quiet surface', (t) async {
    await _pump(t, OpeningNotes(conv: _anon()));
    _allUpright(t);
    final box = t.widget<Container>(find.byKey(const Key('opening_notes'))).decoration! as BoxDecoration;
    expect(box.color, AppTheme.light().colorScheme.surfaceContainerLow);
  });

  testWidgets('the reveal banners share one quiet surface', (t) async {
    await _pump(t, Column(children: [VoiceStepBanner(conv: _anon()), RevealTimerBanner(conv: _anon())]));
    final quiet = AppTheme.light().colorScheme.surfaceContainerLow;
    for (final k in ['voice_step', 'reveal_timer']) {
      expect(t.widget<Material>(find.byKey(Key(k))).color, quiet, reason: k);
    }
  });

  test('the send button wears the one interface accent', () {
    final screen = File('lib/features/chat/screens/chat_screen.dart').readAsStringSync();
    expect(screen.length, greaterThan(2000));
    expect(screen, isNot(contains('ModeLight.')));
    expect(screen, contains('backgroundColor: cs.secondary'));
    expect(File('lib/features/chat/widgets/pin_bar.dart').readAsStringSync(), isNot(contains('secondaryContainer')));
  });

  test('a list line says something the name does not', () async {
    final repo = ChatRepository(fakeClient((o) async {
      if (o.path.contains('/groups/matches')) {
        return Reply(200, {
          'matches': [
            {'id': 'g', 'other_group': {'name': 'Late walk', 'activity': 'dinner'}},
          ],
        });
      }
      return Reply(200, {
        'matches': [
          {'match_id': 'm', 'mode': 'hotel', 'profile': {'anonymous': true}},
        ],
      });
    }));
    final lines = [for (final c in await repo.conversations()) c.subtitle];
    expect(lines, ['Group date, dinner', 'Hotel match']);
  });
}
