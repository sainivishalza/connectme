import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/auth_controller.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/register_screen.dart';
import '../../features/auth/screens/verify_screen.dart';
import '../../features/chat/screens/chat_list_screen.dart';
import '../../features/chat/screens/chat_screen.dart';
import '../../features/chat/screens/media_gallery_screen.dart';
import '../../features/chat/screens/message_search_screen.dart';
import '../../features/chat/screens/starred_screen.dart';
import '../../features/discovery/screens/discover_screen.dart';
import '../../features/picks/screens/daily_picks_screen.dart';
import '../../features/group_dates/screens/browse_groups_screen.dart';
import '../../features/calls/calls_repository.dart';
import '../../features/calls/screens/call_screen.dart';
import '../../features/calls/screens/incoming_call_screen.dart';
import '../../features/games/screens/quiz_screen.dart';
import '../../features/games/screens/truth_or_dare_screen.dart';
import '../../features/games/screens/would_you_rather_screen.dart';
import '../../features/forums/forums_repository.dart';
import '../../features/forums/screens/board_screen.dart';
import '../../features/forums/screens/forums_screen.dart';
import '../../features/forums/screens/thread_screen.dart';
import '../../features/push/screens/notifications_screen.dart';
import '../../features/videos/screens/video_feed_screen.dart';
import '../../features/audio/audio_repository.dart';
import '../../features/audio/screens/audio_list_screen.dart';
import '../../features/audio/screens/audio_room_screen.dart';
import '../../features/communities/communities_repository.dart';
import '../../features/communities/screens/communities_screen.dart';
import '../../features/explore/explore_screen.dart';
import '../../features/safety/blocked_contacts_screen.dart';
import '../../features/live/live_repository.dart';
import '../../features/social/screens/feed_screen.dart';
import '../../features/social/social_repository.dart';
import '../../features/random_chat/screens/random_screen.dart';
import '../../features/live/screens/broadcast_screen.dart';
import '../../features/live/screens/live_list_screen.dart';
import '../../features/live/screens/live_room_screen.dart';
import '../../features/group_dates/screens/create_group_screen.dart';
import '../../features/group_dates/screens/group_dates_screen.dart';
import '../../features/group_dates/screens/group_detail_screen.dart';
import '../../features/group_dates/screens/groups_screen.dart';
import '../../features/hotel_mode/screens/hotel_screen.dart';
import '../../features/payments/screens/payments_screens.dart';
import '../../features/profile/screens/about_you_screen.dart';
import '../../features/profile/screens/edit_profile_screen.dart';
import '../../features/profile/screens/prompts_screen.dart';
import '../../features/profile/screens/profile_score_screen.dart';
import '../../features/digest/unsubscribe_screen.dart';
import '../../features/follows/screens/follows_screen.dart';
import '../../features/paths/screens/paths_screen.dart';
import '../../features/profile/screens/visitors_screen.dart';
import '../../features/investors/invest_screen.dart';
import '../../features/games/screens/most_likely_screen.dart';
import '../../features/games/screens/party_game_screen.dart';
import '../../features/onboarding/welcome_screen.dart';
import '../../features/safety/my_reports_screen.dart';
import '../../features/safety/safety_screen.dart';
import '../../features/app_lock/app_lock_screen.dart';
import '../../features/design/design_gallery_screen.dart';
import '../../features/settings/activity_screen.dart';
import '../../features/settings/appearance_screen.dart';
import '../../features/settings/chat_privacy_screen.dart';
import '../../features/auth/screens/appeal_screen.dart';
import '../../features/levels/screens/levels_screen.dart';
import '../../features/profile/screens/id_check_screen.dart';
import '../../features/quiz/screens/compat_quiz_screen.dart';
import '../../features/profile/screens/profile_screen.dart';
import '../../shared/widgets/states.dart';
import 'app_shell.dart';
import 'deep_links.dart';
import 'not_found_screen.dart';

const _authPaths = {'/login', '/register', '/verify', '/forgot', '/reset'};

/// Pages anyone can open without an account.
const _publicPaths = {'/invest', '/safety/confirm', '/digest/unsubscribe', '/appeal', if (designGalleryEnabled) '/design'};

/// Pure redirect rule, separated so it can be unit-tested.
String? redirectFor(AuthStatus status, String location) {
  final isAuthPage = _authPaths.contains(location);
  // Public pages (the invest board, e-mailed confirm and unsubscribe links) open as they are,
  // even while the session is still being checked: bouncing through the splash
  // route would drop the link and leave the visitor on the login page.
  if (_publicPaths.contains(location)) return null;
  switch (status) {
    case AuthStatus.unknown:
      return location == '/' ? null : '/';
    case AuthStatus.signedOut:
      return isAuthPage ? null : '/login';
    case AuthStatus.signedIn:
      return (isAuthPage || location == '/') ? '/discover' : null;
  }
}

class _AuthRefresh extends ChangeNotifier {
  void poke() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  // The app's outermost navigator. The welcome sits on it, above the bottom-bar shell, so the
  // screens it opens from inside the shell must open on it too: otherwise the shell is added a
  // second time and the app fails with a duplicate-key error.
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  final refresh = _AuthRefresh();
  ref.listen(authControllerProvider.select((s) => s.status), (_, _) => refresh.poke());
  ref.onDispose(refresh.dispose);
  final links = LinkRedirector();

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/',
    refreshListenable: refresh,
    errorBuilder: (_, _) => const NotFoundScreen(),
    redirect: (context, state) => links(ref.read(authControllerProvider).status, state.uri, redirectFor),
    routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Loader())),
      GoRoute(path: '/digest/unsubscribe', builder: (_, s) => DigestUnsubscribeScreen(token: s.uri.queryParameters['token'] ?? '')),
      GoRoute(path: '/safety/confirm', builder: (_, s) => ContactConfirmScreen(token: s.uri.queryParameters['token'] ?? '')),
      GoRoute(path: '/safety/blocked-contacts', builder: (_, _) => const BlockedContactsScreen()),
      GoRoute(path: '/safety/reports', builder: (_, _) => const MyReportsScreen()),
      GoRoute(path: '/safety', builder: (_, s) => SafetyScreen(matchId: s.uri.queryParameters['match'])),
      GoRoute(path: '/invest', builder: (_, _) => const InvestScreen()),
      GoRoute(path: '/appeal', builder: (_, _) => const AppealScreen()),
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, _) => const RegisterScreen()),
      GoRoute(path: '/verify', builder: (_, _) => const VerifyScreen()),
      GoRoute(path: '/forgot', builder: (_, _) => const ForgotScreen()),
      GoRoute(path: '/reset', builder: (_, _) => const VerifyScreen(mode: VerifyMode.resetPassword)),
      GoRoute(path: '/random', builder: (_, _) => const RandomScreen()),
      GoRoute(path: '/masked', builder: (_, _) => const RandomScreen(style: 'truth')),
      GoRoute(path: '/explore', builder: (_, _) => const ExploreScreen()),
      GoRoute(path: '/picks', builder: (_, _) => const DailyPicksScreen()),
      GoRoute(path: '/paths', builder: (_, _) => const PathsScreen()),
      GoRoute(path: '/communities', builder: (_, _) => const CommunitiesScreen()),
      GoRoute(path: '/search', builder: (_, s) => MessageSearchScreen(convId: s.uri.queryParameters['conv'])),
      GoRoute(path: '/starred', builder: (_, s) => StarredScreen(convId: s.uri.queryParameters['conv'] ?? '', group: s.uri.queryParameters['group'] == 'true')),
      GoRoute(path: '/gallery', builder: (_, s) => MediaGalleryScreen(convId: s.uri.queryParameters['conv'] ?? '', group: s.uri.queryParameters['group'] == 'true')),
      GoRoute(
        path: '/community/:id',
        builder: (_, s) => FeedScreen(kind: PostKind.community, community: s.extra! as Community),
      ),
      GoRoute(
        path: '/feed/:kind',
        builder: (_, s) => FeedScreen(
          kind: PostKind.values.firstWhere((k) => k.api == s.pathParameters['kind'], orElse: () => PostKind.moment),
        ),
      ),
      GoRoute(path: '/quiz/:id', builder: (_, s) => QuizScreen(matchId: s.pathParameters['id']!)),
      GoRoute(path: '/td/:id', builder: (_, s) => TruthOrDareScreen(matchId: s.pathParameters['id']!)),
      GoRoute(path: '/party/:id', builder: (_, s) => GroupTruthOrDareScreen(groupMatchId: s.pathParameters['id']!)),
      GoRoute(path: '/masked-room', builder: (_, _) => const MaskedRoomScreen()),
      GoRoute(path: '/mlt/:id', builder: (_, s) => MostLikelyScreen(groupMatchId: s.pathParameters['id']!)),
      GoRoute(path: '/wyr/:id', builder: (_, s) => WouldYouRatherScreen(groupMatchId: s.pathParameters['id']!)),
      GoRoute(path: '/call', builder: (_, s) => CallScreen(started: s.extra! as StartedCall)),
      GoRoute(path: '/call/incoming', builder: (_, s) => IncomingCallScreen(call: s.extra! as CallInfo)),
      GoRoute(path: '/forums', builder: (_, _) => const ForumsScreen()),
      GoRoute(path: '/forums/:slug', builder: (_, s) => BoardScreen(board: s.extra! as Board)),
      GoRoute(path: '/thread/:id', builder: (_, s) => ThreadScreen(threadId: s.pathParameters['id']!)),
      GoRoute(path: '/settings/appearance', builder: (_, _) => const AppearanceScreen()),
      GoRoute(path: '/settings/app-lock', builder: (_, _) => const AppLockScreen()),
      GoRoute(path: '/settings/activity', builder: (_, _) => const ActivityScreen()),
      if (designGalleryEnabled) GoRoute(path: '/design', builder: (_, _) => const DesignGalleryScreen()),
      GoRoute(path: '/settings/chat-privacy', builder: (_, _) => const ChatPrivacyScreen()),
      GoRoute(path: '/settings/notifications', builder: (_, _) => const NotificationsScreen()),
      GoRoute(path: '/videos', builder: (_, _) => const VideoFeedScreen()),
      GoRoute(path: '/audio', builder: (_, _) => const AudioListScreen()),
      GoRoute(
        path: '/audio/:id',
        builder: (_, s) => AudioRoomScreen(roomId: s.pathParameters['id']!, started: s.extra is StartedAudio ? s.extra as StartedAudio : null),
      ),
      GoRoute(path: '/live', builder: (_, _) => const LiveListScreen()),
      GoRoute(path: '/live/broadcast', builder: (_, _) => const BroadcastScreen()),
      GoRoute(
        path: '/live/:id',
        builder: (_, s) => LiveRoomScreen(
          roomId: s.pathParameters['id']!,
          room: s.extra is LiveRoom ? s.extra as LiveRoom : null,
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/discover', builder: (_, _) => const OnboardingGate(child: DiscoverScreen()))]),
          StatefulShellBranch(routes: [GoRoute(path: '/hotel', builder: (_, _) => const HotelScreen())]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/groups',
              builder: (_, _) => const GroupsScreen(),
              routes: [
                GoRoute(path: 'new', builder: (_, _) => const CreateGroupScreen()),
                GoRoute(
                  path: ':id',
                  builder: (_, s) => GroupDetailScreen(groupId: s.pathParameters['id']!),
                  routes: [
                    GoRoute(path: 'browse', builder: (_, s) => BrowseGroupsScreen(groupId: s.pathParameters['id']!)),
                    GoRoute(
                      path: 'dates/:gm',
                      builder: (_, s) => GroupDatesScreen(groupId: s.pathParameters['id']!, matchId: s.pathParameters['gm']!),
                    ),
                  ],
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/chats',
              builder: (_, _) => const ChatListScreen(),
              routes: [
                GoRoute(
                  path: ':id',
                  builder: (_, s) => ChatScreen(
                    convId: s.pathParameters['id']!,
                    isGroup: s.uri.queryParameters['group'] == '1',
                    openGames: s.uri.queryParameters['game'] == '1',
                    focusId: s.uri.queryParameters['focus'],
                  ),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/profile',
              builder: (_, _) => const ProfileScreen(),
              routes: [
                GoRoute(path: 'edit', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const EditProfileScreen()),
                GoRoute(path: 'premium', builder: (_, _) => const SubscriptionScreen()),
                GoRoute(path: 'coins', builder: (_, _) => const CoinShopScreen()),
                GoRoute(path: 'gifts', builder: (_, _) => const GiftsScreen()),
                GoRoute(path: 'verify-id', builder: (_, _) => const IdCheckScreen()),
                GoRoute(path: 'about', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const AboutYouScreen()),
                GoRoute(path: 'prompts', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const PromptsScreen()),
                GoRoute(path: 'score', builder: (_, _) => const ProfileScoreScreen()),
                GoRoute(path: 'quiz', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const CompatQuizScreen()),
                GoRoute(path: 'levels', builder: (_, _) => const LevelsScreen()),
                GoRoute(path: 'following', builder: (_, _) => const FollowsScreen()),
                GoRoute(path: 'visitors', builder: (_, _) => const VisitorsScreen()),
              ],
            ),
          ]),
        ],
      ),
    ],
  );
});
