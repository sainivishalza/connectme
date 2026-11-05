import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Success and danger colours come from `Palette` (or the theme's
/// `colorScheme`), never from the Material colour names, so they stay the same
/// on every screen and in both themes.
void main() {
  test('no screen uses a raw red, green, amber or orange', () {
    final raw = RegExp(r'Colors\.(red|redAccent|green|greenAccent|amber|amberAccent|orange|orangeAccent|deepOrange)\b');
    final offenders = <String>[];
    for (final f in Directory('lib/features').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (raw.hasMatch(lines[i])) offenders.add('${f.path}:${i + 1}');
      }
    }
    expect(offenders, isEmpty, reason: 'use Palette.success / Palette.danger / the theme colours instead');
  });
}
