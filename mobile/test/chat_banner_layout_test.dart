// The anonymous-chat banners put a button beside a sentence. With the app's
// theme a filled button asks for the whole width unless told otherwise, which
// once squeezed the sentence to one letter a line and buried the chat.
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/core/models.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/widgets/reveal_timer_banner.dart';
import 'package:connectme/features/chat/widgets/voice_step_banner.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester t, Widget banner) async {
  t.view.physicalSize = const Size(360, 740);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.light(), home: Scaffold(body: Column(children: [banner])))));
  await t.pump();
}

void _fits(WidgetTester t, String key, Finder sentence) {
  expect(t.takeException(), isNull);
  expect(t.getSize(find.byKey(Key(key))).width, 360, reason: 'the strip spans the screen');
  expect(t.getSize(find.byKey(Key(key))).height, lessThan(140), reason: 'a banner is a strip, not a screen');
  expect(t.getSize(sentence).width, greaterThan(120), reason: 'the sentence keeps room to be read');
}

void main() {
  testWidgets('the voice step banner', (t) async {
    await _pump(t, VoiceStepBanner(conv: Conversation(id: 'm1', title: 'Anonymous', subtitle: '', isGroup: false, anonymous: true, voiceStep: const VoiceStepInfo())));
    _fits(t, 'voice_step', find.textContaining('voice before photos'));
    expect(find.byKey(const Key('voice_step_ask')), findsOneWidget);
  });

  testWidgets('the reveal time offer', (t) async {
    await _pump(t, RevealTimerBanner(conv: Conversation(id: 'm1', title: 'Anonymous', subtitle: '', isGroup: false, anonymous: true, revealTimer: RevealTimerInfo(at: DateTime(2026, 1, 1, 20), needsReply: true))));
    _fits(t, 'reveal_timer', find.byKey(const Key('reveal_timer_offer')));
    expect(find.byKey(const Key('reveal_timer_yes')), findsOneWidget);
  });

  testWidgets('on a wide screen both strips still span it', (t) async {
    final conv = Conversation(id: 'm1', title: 'Anonymous', subtitle: '', isGroup: false, anonymous: true, voiceStep: const VoiceStepInfo(), revealTimer: RevealTimerInfo(at: DateTime(2026, 1, 1, 20), needsReply: true));
    await _pump(t, VoiceStepBanner(conv: conv));
    t.view.physicalSize = const Size(2000, 900);
    await t.pump();
    expect(t.getSize(find.byKey(const Key('voice_step'))).width, 2000);
    await _pump(t, RevealTimerBanner(conv: conv));
    t.view.physicalSize = const Size(2000, 900);
    await t.pump();
    expect(t.getSize(find.byKey(const Key('reveal_timer'))).width, 2000);
  });
}
