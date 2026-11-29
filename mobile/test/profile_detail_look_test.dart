// The profile detail: the photo runs edge to edge and is the one bright thing;
// the facts under it are quiet, and liking is the loudest action.
import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/widgets/profile_card.dart';
import 'package:connectme/features/discovery/widgets/profile_sheet.dart';
import 'package:connectme/features/follows/follow_button.dart';
import 'package:connectme/features/profile/widgets/detail_widgets.dart';
import 'package:connectme/shared/widgets/avatar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'swipe_deck_test.dart' show person, png;

final _scheme = AppTheme.light().colorScheme;

PublicProfile _ana() => PublicProfile.fromJson({
      ...person('a', 'Ana', photos: ['p1'], details: {'goal': 'short_term', 'height_cm': 178}),
      'prompts': [
        {'prompt': 'On a free weekend', 'answer': 'On a rock somewhere.'},
      ],
      'tags': ['climbing'],
    });

Future<void> _open(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  late BuildContext context;
  await t.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(fakeClient((o) async => Reply(404))),
      photoBytesProvider.overrideWith((ref, path) async => png),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: Builder(builder: (c) {
      context = c;
      return const Scaffold();
    })),
  ));
  final p = _ana();
  showProfileSheet(context, p, actions: LikeWithNote(profile: p, onSend: (_, _) {}));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('the photo runs edge to edge, tall, with no box around it', (t) async {
    await _open(t);
    final card = t.widget<Card>(find.descendant(of: find.byType(ProfileCard), matching: find.byType(Card)).first);
    expect((card.shape! as RoundedRectangleBorder).side, BorderSide.none);
    expect(t.getSize(find.byType(ProfileCard)).width, 390);
    final photo = t.getSize(find.byKey(const Key('profile_stage')));
    expect(photo.width, 390);
    expect(photo.height, greaterThanOrEqualTo(390 * 1.2));
    expect(t.widget<Text>(find.descendant(of: find.byType(ProfileCard), matching: find.text('Ana'))).style!.fontSize,
        AppTheme.light().textTheme.headlineLarge!.fontSize);
  });

  testWidgets('facts, prompts and tags are quiet: lines, not filled boxes', (t) async {
    await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(body: Column(children: [
      DetailChips(facts: _ana().details!.facts),
      PromptBlock(prompt: _ana().prompts.first),
    ]))));
    final chip = t.widget<DecoratedBox>(find.descendant(of: find.byType(DetailChips), matching: find.byType(DecoratedBox)).first).decoration as BoxDecoration;
    expect(chip.color, isNull);
    expect(chip.border, isNotNull);
    expect(find.descendant(of: find.byType(PromptBlock), matching: find.byWidgetPredicate((w) => w is Container && (w.decoration as BoxDecoration?)?.color != null)), findsNothing);
  });

  testWidgets('liking leads: Follow is outlined, Send like wears the accent', (t) async {
    await _open(t);
    final list = find.descendant(of: find.byKey(const Key('profile_sheet')), matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.byKey(const Key('follow')), 200, scrollable: list);
    expect(t.widget(find.byKey(const Key('follow'))), isA<OutlinedButton>());
    expect(find.byType(FollowButton), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('send_like_note')), 200, scrollable: list);
    final send = t.widget<FilledButton>(find.byKey(const Key('send_like_note')));
    expect(send.style?.backgroundColor?.resolve({}), _scheme.secondary);
  });

  testWidgets('Super Like is plain ink, not a second accent', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [photoBytesProvider.overrideWith((ref, path) async => png)],
      child: MaterialApp(theme: AppTheme.light(), home: Scaffold(body: SingleChildScrollView(child: ProfileCard(profile: _ana(), onSuperLike: () {})))),
    ));
    await t.pump(const Duration(seconds: 1));
    final star = t.widget<IconButton>(find.descendant(of: find.byKey(const Key('superlike')), matching: find.byType(IconButton)));
    expect(star.color, _scheme.onSurface);
  });
}
