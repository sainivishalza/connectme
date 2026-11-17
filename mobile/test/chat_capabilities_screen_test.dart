import 'package:connectme/core/features.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/screens/chat_screen.dart';
import 'package:connectme/features/chat/widgets/reveal_timer_banner.dart';
import 'package:connectme/features/chat/widgets/voice_step_banner.dart';
import 'package:connectme/features/random_chat/widgets/random_banner.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'chat_rig.dart';

// The rest of what the chat screen shows or hides by kind of conversation:
// the call buttons, the attach sheet, the voice-once toggle, the banners and the
// Truth or Dare link. Written against the screen as it was before it took these
// from ConversationCapabilities, and unchanged by the move.

Conversation _conv({bool group = false, bool anonymous = false, String? peerRef = 'ref-1', DateTime? randomEnds}) =>
    Conversation(id: conv, title: 'Bob', subtitle: '', isGroup: group, anonymous: anonymous, peerRef: peerRef, randomExpiresAt: randomEnds);

final _soon = DateTime.now().add(const Duration(hours: 1));

Future<List<String>> _open(
  WidgetTester t,
  Conversation c, {
  bool group = false,
  bool calls = true,
  bool openGames = false,
}) async {
  t.view.physicalSize = const Size(393, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final went = <String>[];
  final rig = await Rig.create(overrides: [featuresProvider.overrideWith((ref) async => Features({'calls': calls, 'games': true}))]);
  addTearDown(rig.container.dispose);
  rig.server.convs = [c];
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => ChatScreen(convId: conv, isGroup: group, openGames: openGames)),
    GoRoute(
        path: '/td/:id',
        builder: (_, s) {
          went.add('/td/${s.pathParameters['id']}');
          return const Scaffold(body: Text('TD'));
        }),
  ]);
  await t.pumpWidget(UncontrolledProviderScope(container: rig.container, child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router)));
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  return went;
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
}

void main() {
  group('the call buttons', () {
    testWidgets('a one-to-one chat has both', (t) async {
      await _open(t, _conv());
      expect(find.byKey(const Key('call_audio')), findsOneWidget);
      expect(find.byKey(const Key('call_video')), findsOneWidget);
      await _end(t);
    });

    testWidgets('an anonymous match has them too', (t) async {
      await _open(t, _conv(anonymous: true));
      expect(find.byKey(const Key('call_audio')), findsOneWidget);
      await _end(t);
    });

    testWidgets('a Random chat that can still end has none', (t) async {
      await _open(t, _conv(anonymous: true, peerRef: 'pairing:a', randomEnds: _soon));
      expect(find.byKey(const Key('call_audio')), findsNothing);
      expect(find.byKey(const Key('call_video')), findsNothing);
      await _end(t);
    });

    testWidgets('a group chat has none', (t) async {
      await _open(t, _conv(group: true, peerRef: null), group: true);
      expect(find.byKey(const Key('call_audio')), findsNothing);
      await _end(t);
    });

    testWidgets('with the calls switch off, none', (t) async {
      await _open(t, _conv(), calls: false);
      expect(find.byKey(const Key('call_audio')), findsNothing);
      expect(find.byKey(const Key('call_video')), findsNothing);
      await _end(t);
    });
  });

  group('the attach sheet', () {
    testWidgets('a one-to-one chat offers view once, a date plan and a poll', (t) async {
      await _open(t, _conv());
      await t.tap(find.byKey(const Key('attach')));
      await t.pumpAndSettle();
      for (final k in ['attach_view_once', 'attach_invite', 'attach_poll', 'attach_gif', 'attach_photo']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      await _end(t);
    });

    testWidgets('a group chat offers neither view once, nor a date plan, nor a poll', (t) async {
      await _open(t, _conv(group: true, peerRef: null), group: true);
      await t.tap(find.byKey(const Key('attach')));
      await t.pumpAndSettle();
      for (final k in ['attach_view_once', 'attach_invite', 'attach_poll']) {
        expect(find.byKey(Key(k)), findsNothing, reason: k);
      }
      for (final k in ['attach_gif', 'attach_photo', 'attach_video']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      await _end(t);
    });
  });

  group('the voice note opened once', () {
    testWidgets('one-to-one chats have the toggle', (t) async {
      await _open(t, _conv());
      expect(find.byKey(const Key('once_toggle')), findsOneWidget);
      await _end(t);
    });

    testWidgets('group chats do not', (t) async {
      await _open(t, _conv(group: true, peerRef: null), group: true);
      expect(find.byKey(const Key('once_toggle')), findsNothing);
      await _end(t);
    });
  });

  group('the banners', () {
    testWidgets('an anonymous match shows the voice step and the reveal timer, and no Random countdown', (t) async {
      await _open(t, _conv(anonymous: true));
      expect(find.byType(VoiceStepBanner), findsOneWidget);
      expect(find.byType(RevealTimerBanner), findsOneWidget);
      expect(find.byType(RandomBanner), findsNothing);
      await _end(t);
    });

    testWidgets('a chat with someone shown in full shows none of them', (t) async {
      await _open(t, _conv());
      expect(find.byType(VoiceStepBanner), findsNothing);
      expect(find.byType(RevealTimerBanner), findsNothing);
      expect(find.byType(RandomBanner), findsNothing);
      await _end(t);
    });

    testWidgets('a Random chat shows the countdown as well as the staged reveal', (t) async {
      await _open(t, _conv(anonymous: true, peerRef: 'pairing:a', randomEnds: _soon));
      expect(find.byType(RandomBanner), findsOneWidget);
      expect(find.byType(VoiceStepBanner), findsOneWidget);
      await _end(t);
    });

    testWidgets('a group chat shows none, even if it is flagged anonymous', (t) async {
      await _open(t, _conv(group: true, anonymous: true, peerRef: null), group: true);
      expect(find.byType(VoiceStepBanner), findsNothing);
      expect(find.byType(RevealTimerBanner), findsNothing);
      await _end(t);
    });
  });

  group('the Truth or Dare link', () {
    testWidgets('opens the game in a one-to-one chat', (t) async {
      final went = await _open(t, _conv(), openGames: true);
      await t.pumpAndSettle();
      expect(went, ['/td/$conv']);
      await _end(t);
    });

    testWidgets('does nothing in a group chat', (t) async {
      final went = await _open(t, _conv(group: true, peerRef: null), group: true, openGames: true);
      await t.pumpAndSettle();
      expect(went, isEmpty);
      await _end(t);
    });
  });
}
