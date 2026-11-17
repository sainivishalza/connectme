import 'dart:io';

import 'package:connectme/core/models.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/profile/widgets/photo_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every screen uses the shared pill tabs, never a bare TabBar', () {
    final bare = RegExp(r'(?<!Pill)TabBar\(');
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final path = f.path.replaceAll('\\', '/');
      if (path.endsWith('shared/widgets/pill_tabs.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (bare.hasMatch(lines[i]) && !lines[i].trimLeft().startsWith('//')) offenders.add('$path:${i + 1}');
      }
    }
    expect(offenders, isEmpty, reason: 'use PillTabBar (shared/widgets/pill_tabs.dart) so tabs look the same everywhere');
  });

  group('the photo row', () {
    Future<double> rowHeight(WidgetTester t, {required double scale, int photos = 1}) async {
      t.view.physicalSize = const Size(320, 704);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
          home: Scaffold(
            body: PhotoManager(
              photos: [for (var i = 0; i < photos; i++) OwnPhoto('p$i', i == 0 ? 'A caption that runs onto a second line for sure' : '')],
              onAdd: () {},
              onChanged: () {},
            ),
          ),
        ),
      ));
      await t.pump();
      expect(t.takeException(), isNull);
      final h = t.getSize(find.byType(ListView).first).height;
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3)); // let the thumbnail's timers run out
      return h;
    }

    testWidgets('is no taller than it needs to be at the normal text size', (t) async {
      expect(await rowHeight(t, scale: 1.0), lessThan(150));
    });

    testWidgets('grows with the text so the caption is never cut', (t) async {
      final small = await rowHeight(t, scale: 1.0);
      final large = await rowHeight(t, scale: 2.4);
      expect(large, greaterThan(small));
    });

    testWidgets('an empty row stays short', (t) async {
      expect(await rowHeight(t, scale: 1.0, photos: 0), 96);
    });
  });
}
