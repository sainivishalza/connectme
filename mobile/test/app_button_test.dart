import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/shared/widgets/app_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {ThemeData? theme, double textScale = 1}) => MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      home: Scaffold(body: Padding(padding: const EdgeInsets.all(20), child: child)),
    );

void main() {
  testWidgets('a busy button keeps its label, shows a spinner, and ignores taps', (t) async {
    var taps = 0;
    await t.pumpWidget(_host(AppButton(label: 'Sending', busy: true, onPressed: () => taps++)));
    expect(find.text('Sending'), findsOneWidget, reason: 'people should still see what is happening');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await t.tap(find.byType(FilledButton), warnIfMissed: false);
    expect(taps, 0);
  });

  testWidgets('a busy button does not look like a disabled one', (t) async {
    await t.pumpWidget(_host(const Column(children: [
      AppButton(label: 'Busy', busy: true, onPressed: null),
      SizedBox(height: 12),
      AppButton(label: 'Off', onPressed: null),
    ])));
    final scheme = AppTheme.light().colorScheme;
    Color? fill(String label) {
      final b = t.widget<FilledButton>(find.ancestor(of: find.text(label), matching: find.byType(FilledButton)));
      return b.style?.backgroundColor?.resolve({WidgetState.disabled});
    }

    expect(fill('Busy'), scheme.primary, reason: 'busy keeps the button\'s own colour');
    expect(fill('Off'), isNull, reason: 'a disabled button uses the theme\'s faded colour');
  });

  testWidgets('a normal button works, with or without an icon', (t) async {
    var taps = 0;
    await t.pumpWidget(_host(Column(children: [
      AppButton(label: 'Go', onPressed: () => taps++),
      AppButton(label: 'Later', outlined: true, icon: Icons.schedule, onPressed: () => taps += 10),
    ])));
    await t.tap(find.text('Go'));
    await t.tap(find.text('Later'));
    expect(taps, 11);
    expect(find.byIcon(Icons.schedule), findsOneWidget);
  });

  testWidgets('a long label wraps instead of overflowing at the largest text size', (t) async {
    for (final outlined in [false, true]) {
      await t.pumpWidget(_host(
        AppButton(label: 'Send a message to everyone nearby', icon: Icons.send, outlined: outlined, onPressed: () {}),
        textScale: 2.4,
      ));
      expect(t.takeException(), isNull, reason: 'outlined=$outlined');
    }
  });

  testWidgets('the spinner is visible in both themes', (t) async {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      await t.pumpWidget(_host(AppButton(label: 'Working', busy: true, onPressed: () {}), theme: theme));
      await t.pump(const Duration(seconds: 1)); // the theme change animates; wait for it to land
      final p = t.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator));
      expect(p.color, theme.colorScheme.onPrimary);
    }
  });

  testWidgets('the mode picker has a visible track', (t) async {
    await t.pumpWidget(_host(SegmentedButton<int>(
      segments: const [ButtonSegment(value: 0, label: Text('Open')), ButtonSegment(value: 1, label: Text('Incognito'))],
      selected: const {0},
      onSelectionChanged: (_) {},
    )));
    final side = t.widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>)).style;
    expect(AppTheme.light().segmentedButtonTheme.style?.side?.resolve({})?.width, greaterThan(0));
    expect(side, isNull, reason: 'it comes from the theme, not each screen');
  });
}
