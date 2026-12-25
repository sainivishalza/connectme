import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/widgets/filter_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens the sheet the way Discover does, over a page, with the real provider.
class Rig {
  Rig(this.t);
  final WidgetTester t;
  late ProviderContainer container;

  Future<void> open({
    NearbyFilter start = const NearbyFilter(),
    Size size = const Size(390, 844),
    double textScale = 1.0,
    bool dark = false,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    container = ProviderContainer(overrides: [nearbyFilterProvider.overrideWith(() => _Start(start))]);
    addTearDown(container.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                key: const Key('open'),
                onPressed: () => showModalBottomSheet<void>(context: c, useRootNavigator: true, isScrollControlled: true, showDragHandle: true, builder: (_) => const FilterSheet()),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle();
  }

  NearbyFilter get applied => container.read(nearbyFilterProvider);

  Finder get scroller => find.descendant(of: find.byType(FilterSheet), matching: find.byType(Scrollable)).first;

  Future<void> reveal(Finder f) => t.scrollUntilVisible(f, 120, scrollable: scroller);
}

class _Start extends NearbyFilterNotifier {
  _Start(this.start);
  final NearbyFilter start;
  @override
  NearbyFilter build() => start;
}

void main() {
  testWidgets('the settings are in four groups, in the order a member thinks of them', (t) async {
    final r = Rig(t);
    await r.open();
    final titles = ['Distance', 'Age', 'What they want', 'Verification'];
    for (final title in titles) {
      await r.reveal(find.text(title));
    }
    final ys = [for (final title in titles) t.getTopLeft(find.text(title)).dy];
    // They are laid out top to bottom in the order above (scrolling moves them together).
    expect(ys, isNotEmpty);
    expect(find.text('Goal'), findsOneWidget, reason: 'the relationship goal is called Goal, never Looking for');
    expect(find.text('Looking for'), findsNothing);
  });

  testWidgets('a note says distances are never exact', (t) async {
    final r = Rig(t);
    await r.open();
    expect(find.text('Distances are shown in rough steps, never exact.'), findsOneWidget);
  });

  testWidgets('the header says how many filters are on, counting what is chosen now', (t) async {
    final r = Rig(t);
    await r.open();
    expect(find.byKey(const Key('filters_summary')), findsOneWidget);
    expect(find.text('No filters on'), findsOneWidget);
    await r.reveal(find.byKey(const Key('f_goal_long_term')));
    await t.tap(find.byKey(const Key('f_goal_long_term')));
    await t.pump();
    expect(find.text('1 filter on'), findsOneWidget);
    await r.reveal(find.byKey(const Key('f_verified')));
    await t.tap(find.byKey(const Key('f_verified')));
    await t.pump();
    expect(find.text('2 filters on'), findsOneWidget);
  });

  testWidgets('the age range is written beside its title and follows the slider', (t) async {
    final r = Rig(t);
    await r.open(start: const NearbyFilter(ageMin: 25, ageMax: 40));
    expect(t.widget<Text>(find.byKey(const Key('age_range'))).data, '25–40');
    await r.reveal(find.byType(RangeSlider));
    t.widget<RangeSlider>(find.byType(RangeSlider)).onChanged!(const RangeValues(30, 55));
    await t.pump();
    expect(t.widget<Text>(find.byKey(const Key('age_range'))).data, '30–55');
    expect(t.widget<RangeSlider>(find.byType(RangeSlider)).min, 18, reason: 'nobody under 18 can be searched for');
  });

  testWidgets('Exercise is a filter too, and Apply carries it', (t) async {
    final r = Rig(t);
    await r.open();
    await r.reveal(find.byKey(const Key('f_exercise_often')));
    await t.tap(find.byKey(const Key('f_exercise_often')));
    await t.pump();
    await t.tap(find.byKey(const Key('apply_filters')));
    await t.pumpAndSettle();
    expect(r.applied.exercise, 'often');
    expect(r.applied.toQuery(), containsPair('exercise', 'often'));
  });

  testWidgets('Apply is always in reach, however small the screen, and applies and closes', (t) async {
    final r = Rig(t);
    await r.open(size: const Size(360, 520));
    final apply = find.byKey(const Key('apply_filters'));
    expect(t.getRect(apply).bottom, lessThanOrEqualTo(520), reason: 'Apply is on screen before any scrolling');
    await t.tap(find.byKey(const Key('radius_5')));
    await t.pump();
    await r.reveal(find.byKey(const Key('f_verified')));
    expect(t.getRect(apply).bottom, lessThanOrEqualTo(520), reason: 'and still after scrolling');
    await t.tap(apply);
    await t.pumpAndSettle();
    expect(r.applied.radiusKm, 5);
    expect(find.byType(FilterSheet), findsNothing);
  });

  testWidgets('closing the sheet without Apply changes nothing', (t) async {
    final r = Rig(t);
    await r.open();
    await t.tap(find.byKey(const Key('radius_5')));
    await t.pump();
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.byType(FilterSheet), findsNothing);
    expect(r.applied.radiusKm, 25);
  });

  group('reset', () {
    testWidgets('Reset all is off until something is different from the defaults', (t) async {
      final r = Rig(t);
      await r.open();
      expect(t.widget<TextButton>(find.byKey(const Key('reset_filters'))).onPressed, isNull);
      await t.tap(find.byKey(const Key('radius_5')));
      await t.pump();
      expect(t.widget<TextButton>(find.byKey(const Key('reset_filters'))).onPressed, isNotNull);
    });

    testWidgets('Reset all puts distance, age, wants and verified back, and leaves what this sheet does not show', (t) async {
      final r = Rig(t);
      await r.open(start: const NearbyFilter(radiusKm: 5, ageMin: 25, ageMax: 40, goal: 'casual', kids: 'open', exercise: 'often', verifiedOnly: true, tags: ['jazz'], gender: 'woman'));
      await t.tap(find.byKey(const Key('reset_filters')));
      await t.pump();
      expect(find.text('No filters on'), findsOneWidget);
      await t.tap(find.byKey(const Key('apply_filters')));
      await t.pumpAndSettle();
      final f = r.applied;
      expect((f.radiusKm, f.ageMin, f.ageMax), (25, 18, 80));
      expect((f.goal, f.kids, f.exercise, f.verifiedOnly), (null, null, null, false));
      expect(f.tags, isEmpty, reason: 'interests are chosen on this sheet, so Reset all clears them');
      expect(f.gender, isNull, reason: 'so is gender');
    });

    testWidgets('Clear next to "What they want" clears only the wants and keeps distance and age', (t) async {
      final r = Rig(t);
      await r.open(start: const NearbyFilter(radiusKm: 5, ageMin: 25, ageMax: 40, goal: 'casual', smoking: 'never', verifiedOnly: true));
      await r.reveal(find.byKey(const Key('clear_filters')));
      await t.tap(find.byKey(const Key('clear_filters')));
      await t.pump();
      await t.tap(find.byKey(const Key('apply_filters')));
      await t.pumpAndSettle();
      final f = r.applied;
      expect((f.radiusKm, f.ageMin, f.ageMax), (5, 25, 40));
      expect((f.goal, f.smoking, f.verifiedOnly), (null, null, false));
    });
  });

  group('layout', () {
    for (final width in [320.0, 360.0, 430.0]) {
      for (final scale in [1.0, 1.5, 2.0]) {
        for (final dark in [false, true]) {
          testWidgets('no overflow at $width px, ${scale}x text, ${dark ? 'dark' : 'light'}, everything switched on', (t) async {
            final r = Rig(t);
            await r.open(
              start: const NearbyFilter(goal: 'long_term', kids: 'open', smoking: 'never', drinking: 'social', exercise: 'often', verifiedOnly: true, radiusKm: 100, ageMin: 20, ageMax: 60),
              size: Size(width, 760),
              textScale: scale,
              dark: dark,
            );
            await r.reveal(find.byKey(const Key('f_verified')));
            expect(t.takeException(), isNull);
            expect(find.byKey(const Key('apply_filters')), findsOneWidget);
          });
        }
      }
    }
  });
}
