import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/discovery/widgets/profile_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'swipe_deck_test.dart' show person, pumpDeck, people, settle;

PublicProfile _profile({int photos = 0, int prompts = 0}) => PublicProfile.fromJson({
      'ref': 'r1',
      'mode': 'open',
      'anonymous': false,
      'display_name': 'Ana',
      'tags': <String>[],
      'photos': [for (var i = 0; i < photos; i++) '/media/photos/$i'],
      'prompts': [
        for (var i = 0; i < prompts; i++) {'key': 'k$i', 'prompt': 'Question $i', 'answer': 'Answer $i'}
      ],
    });

void main() {
  test('a like carries the pointer, and results, likes-you and matches bring it back', () async {
    final client = fakeClient((o) async {
      if (o.path == '/matching/swipe') return Reply(200, {'matched': true, 'match_id': 'm1', 'their_about': 'photo:0'});
      if (o.path == '/matching/likes-you') {
        return Reply(200, {
          'count': 1,
          'locked': false,
          'profiles': [
            {'ref': 'r1', 'mode': 'open', 'anonymous': false, 'display_name': 'Ana', 'tags': <String>[]}
          ],
          'abouts': {'r1': 'prompt:1'},
        });
      }
      return Reply(404);
    });
    final repo = DiscoveryRepository(client);
    final r = await repo.swipe('r1', 'like', about: 'prompt:2');
    expect(r.theirAbout, 'photo:0');
    expect((client.dio.httpClientAdapter as FakeAdapter).requests.single.data, {'target_ref': 'r1', 'action': 'like', 'about': 'prompt:2'});
    expect((await repo.likesYou()).abouts['r1'], 'prompt:1');
    final m = MatchView.fromJson({
      'match_id': 'm', 'mode': 'open', 'my_about': 'photo:1', 'their_about': 'prompt:0', 'profile': {'ref': 'r', 'mode': 'open', 'anonymous': false},
    });
    expect((m.myAbout, m.theirAbout), ('photo:1', 'prompt:0'));
  });

  testWidgets('the like sheet offers each prompt and photo, and a pointer alone can be sent', (t) async {
    final sent = <(String, String)>[];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LikeWithNote(profile: _profile(photos: 2, prompts: 2), onSend: (n, a) => sent.add((n, a)))))));
    expect(find.byKey(const Key('about_prompt_0')), findsOneWidget);
    expect(find.byKey(const Key('about_prompt_1')), findsOneWidget);
    expect(find.byKey(const Key('about_photo_0')), findsOneWidget);
    expect(find.byKey(const Key('about_photo_1')), findsOneWidget);
    expect(find.text('Question 1'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const Key('send_like_note'))).onPressed, isNull, reason: 'nothing chosen, nothing typed');
    await t.tap(find.byKey(const Key('about_prompt_1')));
    await t.pump();
    await t.tap(find.byKey(const Key('send_like_note')));
    expect(sent, [('', 'prompt:1')]);
  });

  testWidgets('choosing the same one again unchooses it, and a profile with nothing to point at shows no choices', (t) async {
    final sent = <(String, String)>[];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LikeWithNote(profile: _profile(photos: 1), onSend: (n, a) => sent.add((n, a)))))));
    await t.tap(find.byKey(const Key('about_photo_0')));
    await t.pump();
    await t.tap(find.byKey(const Key('about_photo_0')));
    await t.pump();
    await t.enterText(find.byKey(const Key('like_note')), 'Nice');
    await t.pump();
    await t.tap(find.byKey(const Key('send_like_note')));
    expect(sent, [('Nice', '')]);

    await t.pumpWidget(MaterialApp(home: Scaffold(body: LikeWithNote(profile: _profile(), onSend: (n, a) {}))));
    expect(find.byKey(const Key('about_photo_0')), findsNothing);
    expect(find.byKey(const Key('about_prompt_0')), findsNothing);
  });

  testWidgets('the deck sends the pointer with the like, and the next plain like carries none', (t) async {
    final withPrompts = {
      ...person('a', 'Ana'),
      'prompts': [
        {'key': 'k0', 'prompt': 'Best trip', 'answer': 'Lisbon'},
        {'key': 'k1', 'prompt': 'Sunday', 'answer': 'Market'},
      ],
    };
    final a = await pumpDeck(t, people([withPrompts, person('b', 'Bea')]));
    await t.tapAt(t.getRect(find.byKey(const ValueKey('top_a'))).center);
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('about_prompt_1')));
    await t.tap(find.byKey(const Key('about_prompt_1')));
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('send_like_note')));
    await t.tap(find.byKey(const Key('send_like_note')));
    await settle(t);
    expect(a.requests.last.data, {'target_ref': 'a', 'action': 'like', 'about': 'prompt:1'});
    await t.tap(find.byKey(const Key('like')));
    await settle(t);
    expect(a.requests.last.data, {'target_ref': 'b', 'action': 'like'});
  });

  testWidgets('Likes you says which prompt or photo the like is about', (t) async {
    final client = fakeClient((o) async {
      if (o.path == '/matching/likes-you') {
        return Reply(200, {
          'count': 2,
          'locked': false,
          'profiles': [
            {'ref': 'r1', 'mode': 'open', 'anonymous': false, 'display_name': 'Ana', 'tags': <String>[]},
            {'ref': 'r2', 'mode': 'open', 'anonymous': false, 'display_name': 'Bea', 'tags': <String>[]},
          ],
          'abouts': {'r1': 'prompt:1', 'r2': 'photo:0'},
        });
      }
      return Reply(404);
    });
    await t.pumpWidget(ProviderScope(overrides: [apiClientProvider.overrideWithValue(client)], child: const MaterialApp(home: Scaffold(body: LikesYouList()))));
    await t.pumpAndSettle();
    expect(find.text('Liked your prompt 2'), findsOneWidget);
    expect(find.text('Liked your photo 1'), findsOneWidget);
  });

  testWidgets('Likes you quotes your own prompt when your profile is known', (t) async {
    final client = fakeClient((o) async {
      if (o.path == '/users/me') {
        return Reply(200, {
          'prompts': [
            {'key': 'k0', 'prompt': 'Best trip', 'answer': 'Lisbon'},
            {'key': 'k1', 'prompt': 'Sunday', 'answer': 'Market'},
          ],
        });
      }
      if (o.path == '/matching/likes-you') {
        return Reply(200, {
          'count': 2,
          'locked': false,
          'profiles': [
            {'ref': 'r1', 'mode': 'open', 'anonymous': false, 'display_name': 'Ana', 'tags': <String>[]},
            {'ref': 'r2', 'mode': 'open', 'anonymous': false, 'display_name': 'Bea', 'tags': <String>[]},
          ],
          'abouts': {'r1': 'prompt:1', 'r2': 'prompt:7'}, // 7: you no longer have that many prompts
        });
      }
      return Reply(404);
    });
    await t.pumpWidget(ProviderScope(overrides: [apiClientProvider.overrideWithValue(client)], child: const MaterialApp(home: Scaffold(body: LikesYouList()))));
    await t.pumpAndSettle();
    expect(find.text('Liked your answer to “Sunday”'), findsOneWidget);
    expect(find.text('Liked your prompt 8'), findsOneWidget, reason: 'a prompt you have since removed falls back to the position');
  });
}
