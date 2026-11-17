import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// GitHub installs the newest Flutter, which deprecates the old Material and Cupertino
/// libraries in favour of the material_ui and cupertino_ui packages, and counts every
/// use as a failure of `flutter analyze`. A new file that imports the old one passes
/// here on an older Flutter and fails there, so this fails first.
void main() {
  test('no file imports the deprecated Material or Cupertino library', () {
    final bad = <String>[];
    for (final root in ['lib', 'test']) {
      for (final f in Directory(root).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        if (f.path.replaceAll('\\', '/').endsWith('test/imports_test.dart')) continue;
        final text = f.readAsStringSync();
        for (final old in ['package:flutter/material.dart', 'package:flutter/cupertino.dart']) {
          if (text.contains("'$old'")) bad.add('${f.path} imports $old');
        }
      }
    }
    expect(bad, isEmpty, reason: 'use package:material_ui/material_ui.dart (or cupertino_ui) instead:\n${bad.join('\n')}');
  });
}
