import 'package:connectme/core/features.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a fresh server shows the everyday features and hides the risky ones', () {
    const f = Features();
    for (final k in ['social', 'forums', 'games', 'random', 'groups', 'calls', 'levels', 'follows']) {
      expect(f.allows(k), isTrue, reason: k);
    }
    for (final k in ['live', 'audio', 'video', 'investors']) {
      expect(f.allows(k), isFalse, reason: k);
    }
    expect(f.live || f.audio || f.video, isFalse);
  });

  test('the server answer replaces the defaults, and anything it omits is off', () {
    final f = Features.fromJson({'live': true, 'forums': false, 'calls': 'yes'});
    expect(f.live, isTrue);
    expect(f.allows('forums'), isFalse);
    expect(f.allows('calls'), isFalse); // not a real boolean, so not trusted
    expect(f.allows('games'), isFalse); // not mentioned
  });

  test('a tile with no feature is always shown; an unknown feature never is', () {
    const f = Features();
    expect(f.allows(null), isTrue);
    expect(f.allows('made-up'), isFalse);
  });
}
