// With the app's theme a filled button asks for the whole width unless told
// otherwise. In the "away for a while" card that squeezed the sentence to one
// letter a line, so this one runs with the real theme.
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/games/screens/truth_or_dare_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  testWidgets('the take-over card stays readable on a narrow phone', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = fakeClient((o) async => Reply(200, {'active': true, 'round': 2, 'your_turn': false, 'phase': 'choose', 'can_take_over': true, 'skips_left': 2}));
    await t.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: MaterialApp(theme: AppTheme.light(), home: const TruthOrDareScreen(matchId: 'm1', pollInterval: Duration(hours: 1))),
    ));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(t.takeException(), isNull);
    expect(t.getSize(find.text('They have been away for a while')).width, greaterThan(200));
    expect(find.byKey(const Key('td_take_over')), findsOneWidget);
    expect(t.getSize(find.byKey(const Key('td_take_over_card'))).height, lessThan(200));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });
}
