import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/core/theme/spacing.dart';
import 'package:connectme/features/design/design_gallery_screen.dart';
import 'package:connectme/shared/widgets/reveal.dart';
import 'package:connectme/shared/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {bool reduceMotion = false, ThemeData? theme}) => ProviderScope(
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: reduceMotion), child: w!),
        home: Scaffold(body: child),
      ),
    );

void main() {
  group('Reveal', () {
    testWidgets('fades in and rises into place', (t) async {
      await t.pumpWidget(_app(const Reveal(child: Text('hello'))));
      double opacity() => t.widget<Opacity>(find.byType(Opacity)).opacity;
      expect(opacity(), 0);
      await t.pump(Motion.slow ~/ 2);
      expect(opacity(), inExclusiveRange(0, 1));
      await t.pump(Motion.slow);
      expect(opacity(), 1);
    });

    testWidgets('later items wait their turn', (t) async {
      await t.pumpWidget(_app(const Column(children: [Reveal(child: Text('a')), Reveal(index: 4, child: Text('b'))])));
      await t.pump(const Duration(milliseconds: 200));
      final o = t.widgetList<Opacity>(find.byType(Opacity)).map((w) => w.opacity).toList();
      expect(o[0], greaterThan(o[1]), reason: 'the fifth item has not caught up when the first is well on its way');
      await t.pump(const Duration(seconds: 2));
      expect(t.widgetList<Opacity>(find.byType(Opacity)).every((w) => w.opacity == 1), isTrue);
    });

    testWidgets('with reduced motion the child is simply there', (t) async {
      await t.pumpWidget(_app(const Reveal(index: 3, child: Text('hello')), reduceMotion: true));
      expect(t.widget<Opacity>(find.byType(Opacity)).opacity, 1);
    });
  });

  group('Skeleton', () {
    testWidgets('keeps the shape it is given', (t) async {
      await t.pumpWidget(_app(const Center(child: Skeleton(width: 120, height: 20))));
      expect(t.getSize(find.byType(Skeleton)), const Size(120, 20));
    });

    testWidgets('a circle is as wide as it is tall', (t) async {
      await t.pumpWidget(_app(const Center(child: Skeleton(circle: true, height: 48))));
      expect(t.getSize(find.byType(Skeleton)), const Size(48, 48));
    });

    testWidgets('the light moves, and stops with reduced motion', (t) async {
      await t.pumpWidget(_app(const Center(child: Skeleton(width: 100))));
      expect(t.hasRunningAnimations, isTrue);
      await t.pump(const Duration(seconds: 2)); // let the page's own entrance finish first
      await t.pumpWidget(_app(const Center(child: Skeleton(width: 100)), reduceMotion: true));
      await t.pump(const Duration(seconds: 2));
      expect(t.hasRunningAnimations, isFalse, reason: 'a still placeholder must not keep animating');
    });

    testWidgets('the row and card placeholders lay out in both themes', (t) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await t.pumpWidget(_app(
          const SingleChildScrollView(child: Column(children: [SkeletonRow(), SizedBox(width: 200, child: SkeletonCard())])),
          theme: theme,
        ));
        expect(find.byType(SkeletonRow), findsOneWidget);
        expect(t.getSize(find.byType(SkeletonCard)).aspectRatio, closeTo(0.8, 0.01));
      }
    });
  });

  group('tokens', () {
    test('the spacing scale rises and sits on a 4-point grid', () {
      const steps = [Space.x1, Space.x2, Space.x3, Space.x4, Space.x5, Space.x6, Space.x8, Space.x10, Space.x12];
      for (var i = 0; i < steps.length; i++) {
        expect(steps[i] % 4, 0, reason: '${steps[i]}');
        if (i > 0) expect(steps[i], greaterThan(steps[i - 1]));
      }
      expect(Space.tap, greaterThanOrEqualTo(48));
    });

    test('motion is calm: quick < base < slow, and none of it is long', () {
      expect(Motion.quick, lessThan(Motion.base));
      expect(Motion.base, lessThan(Motion.slow));
      expect(Motion.slow, lessThanOrEqualTo(const Duration(milliseconds: 700)));
    });
  });

  group('component gallery', () {
    testWidgets('shows every section in light and dark without errors', (t) async {
      await t.binding.setSurfaceSize(const Size(420, 3000));
      addTearDown(() => t.binding.setSurfaceSize(null));
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await t.pumpWidget(ProviderScope(child: MaterialApp(theme: theme, home: const DesignGalleryScreen())));
        await t.pump(const Duration(seconds: 3));
        for (final title in ['Brand', 'Colour', 'Visibility modes', 'Type', 'Buttons and controls', 'People', 'Conversation', 'Loading, empty and error']) {
          expect(find.text(title, skipOffstage: false), findsOneWidget, reason: title);
        }
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('survives the largest text size the app allows', (t) async {
      await t.binding.setSurfaceSize(const Size(390, 3000));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(2.4)), child: w!),
          home: const DesignGalleryScreen(),
        ),
      ));
      await t.pump(const Duration(seconds: 3));
      expect(t.takeException(), isNull, reason: 'no overflow at 2.4x text');
    });

    test('it is on in debug builds, which is what tests run as', () {
      expect(designGalleryEnabled, isTrue);
    });
  });
}
