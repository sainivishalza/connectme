
import 'package:connectme/core/models.dart';
import 'package:connectme/features/calls/screens/incoming_call_screen.dart';
import 'package:connectme/features/calls/calls_repository.dart';
import 'package:connectme/features/forums/forums_repository.dart';
import 'package:connectme/features/forums/screens/board_screen.dart';
import 'package:connectme/features/chat/screens/chat_screen.dart';
import 'package:connectme/features/settings/activity_screen.dart';
import 'package:connectme/features/profile/screens/edit_profile_screen.dart';
import 'package:connectme/features/profile/screens/id_check_screen.dart';
import 'package:connectme/features/safety/my_reports_screen.dart';
import 'package:connectme/features/auth/screens/register_screen.dart';
import 'package:connectme/features/forums/screens/thread_screen.dart';
import 'package:connectme/features/group_dates/screens/group_detail_screen.dart';
import 'package:connectme/features/audio/screens/audio_list_screen.dart';
import 'package:connectme/features/follows/screens/follows_screen.dart';
import 'package:connectme/features/investors/invest_screen.dart';
import 'package:connectme/features/levels/screens/levels_screen.dart';
import 'package:connectme/features/settings/chat_privacy_screen.dart';
import 'package:connectme/features/quiz/screens/compat_quiz_screen.dart';
import 'package:connectme/features/safety/safety_screen.dart';
import 'package:connectme/features/app_lock/app_lock_screen.dart';
import 'package:connectme/features/live/screens/live_list_screen.dart';
import 'package:connectme/features/group_dates/screens/group_dates_screen.dart';
import 'package:connectme/features/games/screens/truth_or_dare_screen.dart';
import 'package:connectme/features/games/screens/quiz_screen.dart';
import 'package:connectme/features/games/screens/would_you_rather_screen.dart';
import 'package:connectme/features/profile/screens/about_you_screen.dart';
import 'package:connectme/features/profile/screens/prompts_screen.dart';
import 'package:connectme/features/chat/screens/chat_list_screen.dart';
import 'package:connectme/features/push/screens/notifications_screen.dart';
import 'package:connectme/features/settings/appearance_screen.dart';
import 'package:connectme/core/network/token_store.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/features/auth/screens/verify_screen.dart';
import 'package:connectme/features/auth/screens/appeal_screen.dart';
import 'package:connectme/features/chat/screens/media_gallery_screen.dart';
import 'package:connectme/features/chat/screens/message_search_screen.dart';
import 'package:connectme/features/chat/screens/starred_screen.dart';
import 'package:connectme/features/communities/screens/communities_screen.dart';
import 'package:connectme/features/digest/unsubscribe_screen.dart';
import 'package:connectme/features/explore/explore_screen.dart';
import 'package:connectme/features/forums/screens/forums_screen.dart';
import 'package:connectme/features/discovery/discovery_repository.dart';
import 'package:connectme/features/discovery/screens/discover_screen.dart';
import 'package:connectme/features/group_dates/screens/browse_groups_screen.dart';
import 'package:connectme/features/group_dates/screens/create_group_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

/// Screens that no other test opens: each must fit your phone (320 wide) at the
/// text size you use and at the largest size, in both themes.
Future<void> _pump(WidgetTester t, Widget screen, {required ThemeData theme, required double scale, bool nearbyEmpty = false}) async {
  t.view.physicalSize = const Size(320, 704);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final tokens = MemoryTokenStore();
  final client = fakeClient((o) async => Reply(404), tokens: tokens);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => screen),
    GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('LOGIN'))),
  ]);
  await t.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: [
      apiClientProvider.overrideWithValue(client),
      tokenStoreProvider.overrideWithValue(tokens),
      nearbyProvider.overrideWith((ref) async => nearbyEmpty ? <PublicProfile>[] : [PublicProfile.fromJson({'ref': 'a', 'mode': 'open', 'anonymous': false, 'display_name': 'Alexandria Montgomery-Fitzgerald', 'age': 29, 'intro': 'Museums on weekdays, markets on Sundays.', 'distance': 'within 1 km', 'hotel_name': 'The Pearl River Hotel and Residences', 'tags': ['coffee', 'long walks', 'jazz', 'climbing', 'cooking']})]),
    ],
    child: MaterialApp.router(
      theme: theme,
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
      routerConfig: router,
    ),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
  await t.pump(const Duration(seconds: 1));
}

void main() {
  final screens = <String, Widget>{
    'Forgot password': const ForgotScreen(),
    'Verify your email': const VerifyScreen(),
    'Reset your password': const VerifyScreen(mode: VerifyMode.resetPassword),
    'New group': const CreateGroupScreen(),
    'Find groups nearby': const BrowseGroupsScreen(groupId: 'g1'),
    'Nearby list': const Scaffold(body: NearbyList()),
    'Appeal': const AppealScreen(),
    'Shared media': const MediaGalleryScreen(convId: 'c1'),
    'Search messages': const MessageSearchScreen(convId: 'c1'),
    'Starred messages': const StarredScreen(convId: 'c1'),
    'Communities': const CommunitiesScreen(),
    'Unsubscribe': const DigestUnsubscribeScreen(token: 't'),
    'Explore': const ExploreScreen(),
    'Forums': const ForumsScreen(),
    'Incoming call': IncomingCallScreen(call: CallInfo(id: 'c1', matchId: 'm1', video: true, status: 'ringing', mine: false, peer: PublicProfile.fromJson({'ref': 'a', 'mode': 'open', 'anonymous': false, 'display_name': 'Alexandria Montgomery-Fitzgerald', 'age': 29}))),
    'Board': BoardScreen(board: Board(slug: 'advice', title: 'Dating advice and first-date stories', description: 'A long description of what this board is for, so that it wraps.', kind: 'advice', threads: 12)),
    'Chat': const ChatScreen(convId: 'c1', isGroup: false),
    'Activity': const ActivityScreen(),
    'Edit Profile': const EditProfileScreen(),
    'Id Check': const IdCheckScreen(),
    'My Reports': const MyReportsScreen(),
    'Register': const RegisterScreen(),
    'Thread': const ThreadScreen(threadId: 't1'),
    'Group Detail': const GroupDetailScreen(groupId: 'g1'),
    'Audio List': const AudioListScreen(),
    'Follows': const FollowsScreen(),
    'Invest': const InvestScreen(),
    'Levels': const LevelsScreen(),
    'Chat Privacy': const ChatPrivacyScreen(),
    'Compat Quiz': const CompatQuizScreen(),
    'Safety': const SafetyScreen(),
    'App Lock': const AppLockScreen(),
    'Live List': const LiveListScreen(),
    'Group Dates': const GroupDatesScreen(groupId: 'g1', matchId: 'm1'),
    'Truth Or Dare': const TruthOrDareScreen(matchId: 'm1'),
    'Quiz': const QuizScreen(matchId: 'm1'),
    'Would You Rather': const WouldYouRatherScreen(groupMatchId: 'm1'),
    'About You': const AboutYouScreen(),
    'Prompts': const PromptsScreen(),
    'Chat List': const ChatListScreen(),
    'Notifications': const NotificationsScreen(),
    'Appearance': const AppearanceScreen(),
  };
  for (final e in screens.entries) {
    for (final (mode, theme) in [('light', AppTheme.light()), ('dark', AppTheme.dark())]) {
      for (final scale in [1.15, 2.4]) {
        testWidgets('${e.key} fits your phone at text ${scale}x ($mode)', (t) async {
          await _pump(t, e.value, theme: theme, scale: scale);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(hours: 1));
        });
      }
    }
  }

  testWidgets('Nearby with nobody around says so', (t) async {
    await _pump(t, const Scaffold(body: NearbyList()), theme: AppTheme.light(), scale: 1.15, nearbyEmpty: true);
    expect(find.text('No one nearby'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(hours: 1));
  });
}
