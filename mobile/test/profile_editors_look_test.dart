import 'package:connectme/core/models.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/profile/profile_repository.dart';
import 'package:connectme/features/profile/screens/about_you_screen.dart';
import 'package:connectme/features/profile/screens/prompts_screen.dart';
import 'package:connectme/shared/widgets/app_button.dart';
import 'package:connectme/shared/widgets/settings_kit.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

OwnProfile _me() => OwnProfile(ref: 'r', mode: 'open', displayName: 'Maya', age: 29);

Future<void> _pump(
  WidgetTester t,
  Widget screen, {
  ThemeData? theme,
  double textScale = 1.15,
  bool loading = false,
}) async {
  t.view.physicalSize = const Size(320, 704);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      meProvider.overrideWith((ref) => loading ? Future<OwnProfile>.delayed(const Duration(hours: 1), _me) : Future.value(_me())),
      promptBankProvider.overrideWith((ref) async => [const PromptDef('sunday', 'My perfect Sunday is'), const PromptDef('geek', 'I geek out on')]),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      home: screen,
    ),
  ));
  await t.pump();
  await t.pump();
  await t.pump(const Duration(seconds: 1));
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(hours: 2));
}

void main() {
  for (final (name, screen, save) in [
    ('About you', const AboutYouScreen(), 'save_about'),
    ('Your prompts', const PromptsScreen(), 'save_prompts'),
  ]) {
    group(name, () {
      testWidgets('sits on the shared settings page and saves with the shared button', (t) async {
        await _pump(t, screen);
        expect(find.byType(SettingsPage), findsOneWidget);
        await t.scrollUntilVisible(find.byKey(Key(save)), 300, scrollable: find.byType(Scrollable).first);
        expect(find.byKey(Key(save)), findsOneWidget);
        expect(t.widget(find.byKey(Key(save))), isA<AppButton>(), reason: 'not a hand-built Material button');
        await _end(t);
      });

      testWidgets('while loading it keeps the shape of the page with a skeleton, not a spinner', (t) async {
        await _pump(t, screen, loading: true);
        expect(find.byType(SkeletonRow), findsWidgets);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        await _end(t);
      });

      for (final (mode, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
        testWidgets('does not overflow at the largest text size on your phone ($mode)', (t) async {
          await _pump(t, screen, theme: theme, textScale: 2.4);
          expect(t.takeException(), isNull);
          await _end(t);
        });
      }
    });
  }
}
