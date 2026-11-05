import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A page whose shape is known loads as a skeleton, not a spinner (DESIGN.md).
/// These are the only places that keep a spinner, each for a reason: the splash
/// before sign-in is known, a live or audio room and a video are connecting,
/// a game or quiz is waiting for the next turn, and the rest are small pages
/// whose shape is a single card. A new spinner means adding the file here on
/// purpose.
const _mayKeepASpinner = {
  'lib/core/router/app_router.dart',
  'lib/features/audio/screens/audio_room_screen.dart',
  'lib/features/chat/screens/chat_screen.dart',
  'lib/features/games/screens/most_likely_screen.dart',
  'lib/features/games/screens/party_game_screen.dart',
  'lib/features/games/screens/quiz_screen.dart',
  'lib/features/games/screens/truth_or_dare_screen.dart',
  'lib/features/games/screens/would_you_rather_screen.dart',
  'lib/features/hotel_mode/screens/hotel_screen.dart',
  'lib/features/investors/invest_screen.dart',
  'lib/features/levels/screens/levels_screen.dart',
  'lib/features/live/screens/live_room_screen.dart',
  'lib/features/profile/screens/id_check_screen.dart',
  'lib/features/quiz/screens/compat_quiz_screen.dart',
  'lib/features/social/screens/feed_screen.dart',
  'lib/features/videos/screens/video_feed_screen.dart',
};

void main() {
  test('only the listed screens use a spinner while loading', () {
    final using = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final path = f.path.replaceAll(r'\', '/');
      if (path.endsWith('shared/widgets/states.dart')) continue; // the widget itself
      if (f.readAsStringSync().contains('Loader()')) using.add(path);
    }
    expect(using.difference(_mayKeepASpinner), isEmpty, reason: 'use SkeletonList or SkeletonCard here, or add the file to the list with a reason');
    expect(_mayKeepASpinner.difference(using), isEmpty, reason: 'these no longer use a spinner: remove them from the list');
  });
}
