// Who to show: the server could already filter by gender and interests, but the
// app had no way to ask. These are the controls, and the "active" line on the deck.
import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/widgets/deck_card.dart';
import 'package:connectme/features/discovery/widgets/filter_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<ProviderContainer> _open(WidgetTester t, {NearbyFilter start = const NearbyFilter(), List<String> mine = const ['jazz', 'hiking']}) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final container = ProviderContainer(overrides: [
    apiClientProvider.overrideWithValue(fakeClient((o) async => o.path.endsWith('/users/me') ? Reply(200, {'tags': mine}) : Reply(404))),
  ]);
  addTearDown(container.dispose);
  container.read(nearbyFilterProvider.notifier).set(start);
  await t.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(theme: AppTheme.light(), home: const Scaffold(body: FilterSheet())),
  ));
  await t.pumpAndSettle();
  return container;
}

Future<void> _show(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(f, 120, scrollable: find.byType(Scrollable).first);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Key key) async {
  await _show(t, find.byKey(key));
  await t.tap(find.byKey(key));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('choose who to see by gender, and take it off again', (t) async {
    final c = await _open(t);
    await _tap(t, const Key('f_gender_woman'));
    await _tap(t, const Key('f_gender_man'));
    await t.tap(find.byKey(const Key('apply_filters')));
    await t.pumpAndSettle();
    expect(c.read(nearbyFilterProvider).gender, 'man', reason: 'one choice at a time');
    expect(c.read(nearbyFilterProvider).toQuery()['gender'], 'man');
  });

  testWidgets('pick from your own interests or type another', (t) async {
    final c = await _open(t);
    await _tap(t, const Key('f_tag_jazz'));
    await _show(t, find.byKey(const Key('f_tag_input')));
    await t.enterText(find.byKey(const Key('f_tag_input')), ' Board Games ');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('f_tag_board games')), findsOneWidget);
    expect(find.text('2 filters on'), findsNothing, reason: 'interests count as one filter');
    expect(find.text('1 filter on'), findsOneWidget);
    await t.tap(find.byKey(const Key('apply_filters')));
    await t.pumpAndSettle();
    expect(c.read(nearbyFilterProvider).tags, ['jazz', 'board games']);
  });

  testWidgets('a word the server would refuse is not added', (t) async {
    final c = await _open(t);
    await _show(t, find.byKey(const Key('f_tag_input')));
    await t.enterText(find.byKey(const Key('f_tag_input')), 'no!');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('f_tag_no!')), findsNothing);
    await t.tap(find.byKey(const Key('apply_filters')));
    await t.pumpAndSettle();
    expect(c.read(nearbyFilterProvider).tags, isEmpty);
  });

  testWidgets('a swipe card says when someone was active, never for an anonymous one', (t) async {
    PublicProfile p(bool anonymous) => PublicProfile.fromJson({'ref': 'r', 'mode': anonymous ? 'incognito' : 'open', 'anonymous': anonymous, 'display_name': 'Ana', 'active': 'today'});
    for (final anonymous in [false, true]) {
      await t.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.light(), home: Scaffold(body: SizedBox(width: 390, height: 640, child: DeckCard(profile: p(anonymous)))))));
      await t.pump();
      expect(find.text('Active today'), anonymous ? findsNothing : findsOneWidget);
    }
  });
}
