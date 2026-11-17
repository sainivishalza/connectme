import 'package:connectme/core/models.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/payments/payments_repository.dart';
import 'package:connectme/features/profile/profile_repository.dart';
import 'package:connectme/features/profile/screens/profile_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

OwnProfile _me() => OwnProfile(ref: 'r', mode: 'open', displayName: 'Maya', age: 29);

Future<List<String>> _pump(WidgetTester t, {Size size = const Size(400, 4000), double textScale = 1, ThemeData? theme}) async {
  final went = <String>[];
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  GoRoute stub(String path) => GoRoute(path: path, builder: (_, _) {
        went.add(path);
        return const Scaffold(body: Text('STUB'));
      });
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => const ProfileScreen()),
    stub('/settings/activity'),
    stub('/settings/chat-privacy'),
    stub('/settings/appearance'),
    stub('/safety'),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      meProvider.overrideWith((ref) async => _me()),
      accountProvider.overrideWith((ref) async => Account.fromJson({'coins': 120, 'tier': 'gold'})),
    ],
    child: MaterialApp.router(
      theme: theme ?? AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)), child: w!),
      routerConfig: router,
    ),
  ));
  await t.pump();
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  return went;
}

Future<void> _end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 3));
}

Future<void> _open(WidgetTester t, String tab) async {
  final finder = find.byKey(Key('tab_$tab'));
  final list = find.byType(Scrollable).first;
  await t.drag(list, const Offset(0, 6000)); // back to the top, where the tabs sit under the header
  await t.pumpAndSettle();
  await t.scrollUntilVisible(finder, 200, scrollable: list);
  await t.ensureVisible(finder); // fully on screen, not just touching the bottom edge
  await t.pump();
  await t.tap(finder);
  await t.pumpAndSettle();
}

/// Every row that is always on the page, and the one tab it belongs to.
const _rows = {
  'profile': ['about_you', 'your_prompts', 'verify_id', 'quiz', 'invisible'],
  'privacy': ['safety', 'chat_privacy', 'app_lock', 'change_password', 'activity', 'export_data'],
  'account': ['notifications', 'appearance', 'logout_everywhere', 'delete_account'],
};

void main() {
  // A tap that misses its target must fail the test, not pass it without doing anything.
  WidgetController.hitTestWarningShouldBeFatal = true;

  group('the tabs', () {
    testWidgets('there are three, and Profile is open first', (t) async {
      await _pump(t);
      for (final k in _rows.keys) {
        expect(find.byKey(Key('tab_$k')), findsOneWidget, reason: k);
      }
      expect(find.byKey(const Key('about_you')), findsOneWidget);
      expect(find.byKey(const Key('activity')), findsNothing);
      await _end(t);
    });

    testWidgets('each row lives on exactly one tab, and nothing was lost', (t) async {
      await _pump(t);
      for (final open in _rows.keys) {
        await _open(t, open);
        for (final entry in _rows.entries) {
          for (final k in entry.value) {
            expect(find.byKey(Key(k)), entry.key == open ? findsOneWidget : findsNothing, reason: '$k on the $open tab');
          }
        }
      }
      await _end(t);
    });

    testWidgets('the header, plan and coins stay in view on every tab', (t) async {
      await _pump(t);
      for (final open in _rows.keys) {
        await _open(t, open);
        for (final k in ['profile_header', 'quick_plan', 'quick_coins']) {
          expect(find.byKey(Key(k)), findsOneWidget, reason: '$k on $open');
        }
      }
      await _end(t);
    });

    testWidgets('Sign-in activity is on Privacy and still opens its screen', (t) async {
      final went = await _pump(t);
      await _open(t, 'privacy');
      await t.tap(find.byKey(const Key('activity')));
      await t.pumpAndSettle();
      expect(went, ['/settings/activity']);
      await _end(t);
    });

    testWidgets('Sign out and Delete my account are together on Account, with the delete in the error colour', (t) async {
      await _pump(t);
      await _open(t, 'account');
      expect(find.text('Sign out'), findsOneWidget);
      expect(find.byKey(const Key('delete_account')), findsOneWidget);
      final title = t.widget<Text>(find.descendant(of: find.byKey(const Key('delete_account')), matching: find.text('Delete my account')));
      expect(title.style?.color, AppTheme.light().colorScheme.error);
      await _end(t);
    });

    testWidgets('coming back to a tab shows the same rows', (t) async {
      await _pump(t);
      await _open(t, 'privacy');
      await _open(t, 'profile');
      expect(find.byKey(const Key('about_you')), findsOneWidget);
      expect(find.byKey(const Key('activity')), findsNothing);
      await _end(t);
    });

    for (final (name, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      testWidgets('the labels fit a 320 px phone at the largest text size, on every tab ($name)', (t) async {
        await _pump(t, size: const Size(320, 704), textScale: 2.4, theme: theme);
        expect(t.takeException(), isNull);
        for (final open in _rows.keys) {
          await _open(t, open);
          expect(t.takeException(), isNull, reason: open);
        }
        await _end(t);
      });
    }

    for (final scale in [1.0, 1.5, 2.4]) {
      testWidgets('no label is cut off at the edge of its tab, text ${scale}x on a 320 px phone', (t) async {
        await _pump(t, size: const Size(320, 4000), textScale: scale);
        for (final entry in {'profile': 'Profile', 'privacy': 'Privacy', 'account': 'Account'}.entries) {
          final tab = t.getRect(find.byKey(Key('tab_${entry.key}')));
          final label = find.descendant(of: find.byKey(Key('tab_${entry.key}')), matching: find.text(entry.value));
          final para = t.renderObject<RenderParagraph>(label);
          expect(para.didExceedMaxLines, isFalse, reason: '${entry.value} lost letters');
          final boxes = para.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: entry.value.length));
          final left = para.localToGlobal(Offset(boxes.first.left, 0)).dx;
          final right = para.localToGlobal(Offset(boxes.last.right, 0)).dx;
          expect(left, greaterThanOrEqualTo(tab.left - 0.5), reason: '${entry.value} starts outside its tab');
          expect(right, lessThanOrEqualTo(tab.right + 0.5), reason: '${entry.value} runs past its tab');
        }
        await _end(t);
      });
    }

    testWidgets('a tab is a full-size tap target', (t) async {
      await _pump(t);
      for (final k in _rows.keys) {
        expect(t.getSize(find.byKey(Key('tab_$k'))).height, greaterThanOrEqualTo(44), reason: k);
      }
      await _end(t);
    });
  });
}
