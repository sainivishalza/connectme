import 'package:connectme/core/models.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/follows/follow_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// The app theme gives filled buttons the full width of their parent. The follow
/// button sits in a row next to the follower count, so it must keep its own
/// width; other tests mount it under the default theme and never saw this.
void main() {
  for (final dark in [false, true]) {
    for (final following in [false, true]) {
      testWidgets('the follow button lays out under the app theme (${dark ? 'dark' : 'light'}, ${following ? 'following' : 'not following'})', (t) async {
        t.view.physicalSize = const Size(390, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final p = PublicProfile.fromJson({
          'ref': 'r',
          'mode': 'open',
          'anonymous': false,
          'display_name': 'Ana',
          'photos': <String>[],
          'tags': <String>[],
          'followers': 4,
          'following': following,
        });
        await t.pumpWidget(ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(fakeClient((o) async => Reply(204)))],
          child: MaterialApp(theme: dark ? AppTheme.dark() : AppTheme.light(), home: Scaffold(body: FollowButton(profile: p))),
        ));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('4 followers'), findsOneWidget);
        final button = t.getSize(find.byKey(Key(following ? 'unfollow' : 'follow')));
        expect(button.width, lessThan(260), reason: 'the button hugs its label; it does not fill the row');
        expect(button.height, greaterThanOrEqualTo(44));
      });
    }
  }

  for (final width in [320.0, 360.0]) {
    testWidgets('the follow row fits at $width px with large text and a long follower count', (t) async {
      t.view.physicalSize = Size(width, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final p = PublicProfile.fromJson({
        'ref': 'r',
        'mode': 'open',
        'anonymous': false,
        'display_name': 'Ana',
        'photos': <String>[],
        'tags': <String>[],
        'followers': 1234567,
        'following': false,
      });
      await t.pumpWidget(ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(fakeClient((o) async => Reply(204)))],
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.5)), child: child!),
          home: Scaffold(body: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: FollowButton(profile: p))),
        ),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
