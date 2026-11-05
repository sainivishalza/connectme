import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// An icon on its own says nothing to a screen reader. Every icon button gets a
/// tooltip, which is also what it is announced as.
void main() {
  test('every icon button has a tooltip', () {
    final start = RegExp(r'\bIconButton(?:\.(?:filled|filledTonal|outlined))?\(');
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final s = f.readAsStringSync();
      for (final m in start.allMatches(s)) {
        var depth = 1, j = m.end;
        while (j < s.length && depth > 0) {
          if (s[j] == '(') depth++;
          if (s[j] == ')') depth--;
          j++;
        }
        if (!s.substring(m.start, j).contains('tooltip:')) {
          offenders.add('${f.path.replaceAll(r'\', '/')}:${s.substring(0, m.start).split('\n').length}');
        }
      }
    }
    expect(offenders, isEmpty, reason: 'add tooltip: to each of these icon buttons');
  });
}
