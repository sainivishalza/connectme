import 'package:connectme/features/chat/data/chat_models.dart';
import 'package:connectme/features/chat/widgets/card_bubble.dart';
import 'package:connectme/features/chat/widgets/card_sheets.dart';
import 'package:connectme/features/chat/widgets/message_bubble.dart';
import 'package:connectme/features/chat/widgets/message_menu.dart';
import 'package:connectme/features/chat/widgets/pin_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

final _soon = DateTime.now().add(const Duration(days: 2));

ChatMessage _invite({bool mine = false, Map<String, String> answers = const {}, DateTime? at, String place = 'Cafe Luna'}) => ChatMessage(
      id: 'i1',
      fromMe: mine,
      kind: MsgKind.card,
      createdAt: DateTime(2026, 1, 1),
      text: 'Date invite: Dinner',
      card: {'k': 'invite', 't': 'Dinner', 'at': (at ?? _soon).toUtc().toIso8601String(), if (place.isNotEmpty) 'p': place},
      answers: answers,
    );

ChatMessage _poll({Map<String, String> answers = const {}}) => ChatMessage(
      id: 'p1',
      fromMe: false,
      kind: MsgKind.card,
      createdAt: DateTime(2026, 1, 1),
      text: 'Poll: Where?',
      card: {'k': 'poll', 'q': 'Where?', 'o': ['Pizza', 'Sushi', 'Tacos']},
      answers: answers,
    );

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  group('invite card', () {
    testWidgets('shows what, when and where, and the recipient can accept or decline', (t) async {
      final answers = <bool>[];
      await t.pumpWidget(_host(InviteCard(message: _invite(), fg: Colors.black, onAnswer: answers.add)));
      expect(find.text('Dinner'), findsOneWidget);
      expect(find.text('Cafe Luna'), findsOneWidget);
      expect(find.byKey(const Key('invite_when')), findsOneWidget);
      await t.tap(find.byKey(const Key('invite_accept')));
      await t.tap(find.byKey(const Key('invite_decline')));
      expect(answers, [true, false]);
    });

    testWidgets('after answering, the buttons are replaced by the answer', (t) async {
      await t.pumpWidget(_host(InviteCard(message: _invite(answers: {'me': 'yes'}), fg: Colors.black, onAnswer: (_) {})));
      expect(find.text('You accepted'), findsOneWidget);
      expect(find.byKey(const Key('invite_accept')), findsNothing);
    });

    testWidgets('the sender sees how it was answered, and no buttons', (t) async {
      for (final (answers, label) in [
        (<String, String>{}, 'Waiting for their answer'),
        (<String, String>{'them': 'yes'}, 'They accepted'),
        (<String, String>{'them': 'no'}, 'They declined'),
      ]) {
        await t.pumpWidget(_host(InviteCard(message: _invite(mine: true, answers: answers), fg: Colors.black, onAnswer: (_) {})));
        expect(find.text(label), findsOneWidget, reason: label);
        expect(find.byKey(const Key('invite_accept')), findsNothing);
      }
    });

    testWidgets('a date in the past can no longer be answered', (t) async {
      await t.pumpWidget(_host(InviteCard(message: _invite(at: DateTime.now().subtract(const Duration(days: 1))), fg: Colors.black, onAnswer: (_) {})));
      expect(find.text('This date has passed'), findsOneWidget);
      expect(find.byKey(const Key('invite_accept')), findsNothing);
    });

    testWidgets('no place is fine', (t) async {
      await t.pumpWidget(_host(InviteCard(message: _invite(place: ''), fg: Colors.black, onAnswer: (_) {})));
      expect(find.byIcon(Icons.place_outlined), findsNothing);
    });
  });

  group('poll card', () {
    testWidgets('shows the options with their votes, and a tap votes', (t) async {
      final taps = <int>[];
      await t.pumpWidget(_host(PollCard(message: _poll(answers: {'me': '1', 'them': '1'}), fg: Colors.black, onVote: taps.add)));
      expect(find.text('Where?'), findsOneWidget);
      expect(find.byKey(const Key('poll_count_1')), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('poll_count_1'))).data, '2');
      expect(t.widget<Text>(find.byKey(const Key('poll_count_0'))).data, '0');
      expect(find.text('2 votes'), findsOneWidget);
      await t.tap(find.byKey(const Key('poll_opt_2')));
      expect(taps, [2]);
    });

    testWidgets('says so when nobody has voted', (t) async {
      await t.pumpWidget(_host(PollCard(message: _poll(), fg: Colors.black, onVote: (_) {})));
      expect(find.text('No votes yet'), findsOneWidget);
    });
  });

  group('bubble labels', () {
    ChatMessage text({bool edited = false, bool forwarded = false}) =>
        ChatMessage(id: 't', fromMe: true, kind: MsgKind.text, createdAt: DateTime(2026, 1, 1, 9), text: 'hello', edited: edited, forwarded: forwarded);

    testWidgets('an edited message says edited, a forwarded one says forwarded', (t) async {
      await t.pumpWidget(_host(MessageBubble(message: text(edited: true, forwarded: true))));
      expect(find.byKey(const Key('edited_label')), findsOneWidget);
      expect(find.byKey(const Key('forwarded_label')), findsOneWidget);
    });

    testWidgets('a normal message has neither', (t) async {
      await t.pumpWidget(_host(MessageBubble(message: text())));
      expect(find.byKey(const Key('edited_label')), findsNothing);
      expect(find.byKey(const Key('forwarded_label')), findsNothing);
    });

    testWidgets('a card in the bubble answers through onAnswer', (t) async {
      final got = <(String, String)>[];
      await t.pumpWidget(_host(MessageBubble(message: _invite(), onAnswer: (m, v) => got.add((m.id, v)))));
      await t.tap(find.byKey(const Key('invite_accept')));
      await t.pumpWidget(_host(MessageBubble(message: _poll(), onAnswer: (m, v) => got.add((m.id, v)))));
      await t.tap(find.byKey(const Key('poll_opt_0')));
      expect(got, [('i1', 'yes'), ('p1', '0')]);
    });

    testWidgets('a card still being sent cannot be answered', (t) async {
      final m = ChatMessage(id: 'tmp-1', fromMe: false, kind: MsgKind.card, createdAt: DateTime.now(), card: _invite().card, pending: true);
      await t.pumpWidget(_host(MessageBubble(message: m, onAnswer: (_, _) => fail('pending'))));
      await t.tap(find.byKey(const Key('invite_accept')), warnIfMissed: false);
    });
  });

  group('message menu', () {
    Future<MessageAction?> open(WidgetTester t, ChatMessage m, {bool pinned = false, DateTime? now}) async {
      MessageAction? result;
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(body: TextButton(onPressed: () async => result = await showMessageMenu(c, m, pinned: pinned, now: now), child: const Text('menu'))),
        ),
      ));
      await t.tap(find.text('menu'));
      await t.pumpAndSettle();
      return result;
    }

    ChatMessage mine(DateTime at, {MsgKind kind = MsgKind.text}) =>
        ChatMessage(id: 'a', fromMe: true, kind: kind, createdAt: at, text: kind == MsgKind.text ? 'hi' : '');

    testWidgets('my recent text can be edited, pinned, forwarded and unsent', (t) async {
      final now = DateTime(2026, 1, 1, 12);
      await open(t, mine(now.subtract(const Duration(minutes: 3))), now: now);
      for (final k in ['menu_edit', 'menu_pin', 'menu_forward', 'menu_unsend', 'menu_copy', 'menu_reply']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
    });

    testWidgets('after 15 minutes there is no Edit', (t) async {
      final now = DateTime(2026, 1, 1, 12);
      await open(t, mine(now.subtract(const Duration(minutes: 16))), now: now);
      expect(find.byKey(const Key('menu_edit')), findsNothing);
      expect(find.byKey(const Key('menu_unsend')), findsOneWidget);
    });

    testWidgets("someone else's message cannot be edited or unsent", (t) async {
      final m = ChatMessage(id: 'b', fromMe: false, kind: MsgKind.text, createdAt: DateTime.now(), text: 'yo');
      await open(t, m);
      expect(find.byKey(const Key('menu_edit')), findsNothing);
      expect(find.byKey(const Key('menu_unsend')), findsNothing);
      expect(find.byKey(const Key('menu_forward')), findsOneWidget);
    });

    testWidgets('a view-once photo, a voice note and a card cannot be forwarded', (t) async {
      for (final m in [
        ChatMessage(id: 'v', fromMe: false, kind: MsgKind.image, createdAt: DateTime.now(), viewOnce: true, mediaKey: 'k'),
        ChatMessage(id: 'n', fromMe: false, kind: MsgKind.voice, createdAt: DateTime.now(), mediaKey: 'k'),
        _invite(),
      ]) {
        await open(t, m);
        expect(find.byKey(const Key('menu_forward')), findsNothing, reason: '${m.kind} ${m.viewOnce}');
        Navigator.of(t.element(find.byType(Scaffold).first)).maybePop();
      }
    });

    testWidgets('a normal photo can be forwarded', (t) async {
      await open(t, ChatMessage(id: 'p', fromMe: false, kind: MsgKind.image, createdAt: DateTime.now(), mediaKey: 'k'));
      expect(find.byKey(const Key('menu_forward')), findsOneWidget);
    });

    testWidgets('pin and unpin return the right action', (t) async {
      final m = mine(DateTime.now());
      var r = await open(t, m);
      await t.tap(find.byKey(const Key('menu_pin')));
      await t.pumpAndSettle();
      expect(find.text('menu'), findsOneWidget);
      r = null;
      var action = '';
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final a = await showMessageMenu(c, m, pinned: true);
                action = a is PinAction ? 'pin=${a.pin}' : '$a';
              },
              child: const Text('menu'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('menu'));
      await t.pumpAndSettle();
      expect(find.text('Unpin'), findsOneWidget);
      await t.tap(find.byKey(const Key('menu_pin')));
      await t.pumpAndSettle();
      expect(action, 'pin=false');
      expect(r, isNull);
    });
  });

  testWidgets('the pin bar shows the message, jumps on tap and unpins on close', (t) async {
    var jumped = 0, closed = 0;
    final m = ChatMessage(id: 'a', fromMe: true, kind: MsgKind.text, createdAt: DateTime.now(), text: 'Dinner is at 8');
    await t.pumpWidget(_host(PinBar(message: m, excerpt: 'Dinner is at 8', onTap: () => jumped++, onClose: () => closed++)));
    expect(find.text('Dinner is at 8'), findsOneWidget);
    await t.tap(find.byKey(const Key('pin_bar')));
    await t.tap(find.byKey(const Key('pin_close')));
    expect((jumped, closed), (1, 1));
  });

  group('forms', () {
    Future<T?> run<T>(WidgetTester t, Future<T?> Function(BuildContext) open, Future<void> Function() act) async {
      T? result;
      await t.pumpWidget(MaterialApp(
        home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () async => result = await open(c), child: const Text('go')))),
      ));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await act();
      await t.pumpAndSettle();
      return result;
    }

    testWidgets('the invite form sends a named date in the future', (t) async {
      final r = await run<InviteDraft>(t, (c) => showInviteSheet(c), () async {
        await t.enterText(find.byKey(const Key('invite_title')), 'Sunset walk');
        await t.enterText(find.byKey(const Key('invite_place')), 'The pier');
        await t.pump();
        await t.tap(find.byKey(const Key('invite_send')));
      });
      expect(r?.title, 'Sunset walk');
      expect(r?.place, 'The pier');
      expect(r!.at.isAfter(DateTime.now()), isTrue);
    });

    testWidgets('the invite form will not send without a name', (t) async {
      final r = await run<InviteDraft>(t, (c) => showInviteSheet(c), () async {
        await t.enterText(find.byKey(const Key('invite_title')), '   ');
        await t.pump();
        expect(t.widget<FilledButton>(find.byKey(const Key('invite_send'))).onPressed, isNull);
        await t.tapAt(const Offset(5, 5));
      });
      expect(r, isNull);
    });

    testWidgets('the poll form needs a question and two options, and allows up to four', (t) async {
      final r = await run<PollDraft>(t, (c) => showPollSheet(c), () async {
        expect(t.widget<FilledButton>(find.byKey(const Key('poll_send'))).onPressed, isNull);
        await t.enterText(find.byKey(const Key('poll_question')), 'Where?');
        await t.enterText(find.byKey(const Key('poll_option_0')), 'Pizza');
        await t.pump();
        expect(t.widget<FilledButton>(find.byKey(const Key('poll_send'))).onPressed, isNull, reason: 'one option is not a poll');
        await t.enterText(find.byKey(const Key('poll_option_1')), 'Sushi');
        await t.tap(find.byKey(const Key('poll_add_option')));
        await t.pump();
        await t.tap(find.byKey(const Key('poll_add_option')));
        await t.pump();
        expect(find.byKey(const Key('poll_add_option')), findsNothing, reason: 'four is the limit');
        await t.tap(find.byKey(const Key('poll_send')));
      });
      expect(r?.question, 'Where?');
      expect(r?.options, ['Pizza', 'Sushi', '', '']);
    });

    testWidgets('the edit dialog returns the new text', (t) async {
      final m = ChatMessage(id: 'a', fromMe: true, kind: MsgKind.text, createdAt: DateTime.now(), text: 'old');
      final r = await run<String>(t, (c) => showEditDialog(c, m), () async {
        expect(find.text('old'), findsOneWidget);
        await t.enterText(find.byKey(const Key('edit_field')), 'new text');
        await t.tap(find.byKey(const Key('edit_save')));
      });
      expect(r, 'new text');
    });
  });
}
