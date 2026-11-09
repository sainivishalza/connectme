import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/models/json.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../discovery/discovery_repository.dart' show SwipeResult;

/// One member chosen for you today. [id] belongs to this pick alone: it names
/// you, today and that member, and means nothing anywhere else, so it is what a
/// like or a pass is sent with. [card] is exactly what the server chose to show:
/// an anonymous member is only a veil and a few interests.
class Pick {
  const Pick({required this.id, required this.state, required this.card});

  final String id;

  /// What you did about it: new, liked, superliked, passed or matched.
  final String state;
  final PublicProfile card;

  /// Still waiting for a Like or a Pass.
  bool get open => state == 'new';

  /// A pass is permanent and withdraws consent, so a passed pick is not shown again.
  bool get shown => state != 'passed';

  factory Pick.fromJson(Map<String, dynamic> j) => Pick(
        id: jsonString(j['id']),
        state: jsonString(j['state']).isEmpty ? 'new' : jsonString(j['state']),
        card: PublicProfile.fromJson(Map<String, dynamic>.from((j['card'] as Map?) ?? const {})),
      );
}

/// Today's picks, and what to say when there are none.
class PickDay {
  const PickDay({required this.day, required this.nextAt, this.hint, this.picks = const []});

  final String day;

  /// When the next picks arrive.
  final DateTime nextAt;

  /// Why there are none, when the member can do something about it:
  /// `no_goal` or `few_tags`.
  final String? hint;
  final List<Pick> picks;

  factory PickDay.fromJson(Map<String, dynamic> j) => PickDay(
        day: jsonString(j['day']),
        nextAt: DateTime.tryParse(jsonString(j['next_at']))?.toUtc() ?? DateTime.now().toUtc().add(const Duration(hours: 24)),
        hint: jsonString(j['hint']).isEmpty ? null : jsonString(j['hint']),
        picks: listOf(j['picks'], Pick.fromJson),
      );
}

/// "New picks in 5 h 20 min": how long until the next ones, in plain words.
String nextPicksIn(DateTime nextAt, DateTime now) {
  final left = nextAt.difference(now);
  if (left.isNegative || left == Duration.zero) return 'New picks are ready';
  if (left.inMinutes < 1) return 'New picks in under a minute';
  if (left.inHours < 1) return 'New picks in ${left.inMinutes} min';
  final h = left.inHours;
  final m = left.inMinutes - h * 60;
  return m == 0 ? 'New picks in $h h' : 'New picks in $h h $m min';
}

class PicksRepository {
  PicksRepository(this._api);
  final ApiClient _api;

  Future<PickDay> today() async => PickDay.fromJson(await _api.getMap('/picks/today'));

  /// A like or a pass for one pick. Only the action is sent: the server finds
  /// the member from the pick, so the app never handles anyone's real reference.
  Future<SwipeResult> swipe(String pickId, String action) async {
    final m = await _api.postMap('/picks/$pickId/swipe', body: {'action': action});
    return SwipeResult(matched: m['matched'] == true, matchId: m['match_id'] as String?, theirComment: (m['their_comment'] as String?) ?? '');
  }
}

final picksRepositoryProvider = Provider<PicksRepository>((ref) => PicksRepository(ref.watch(apiClientProvider)));

final todayPicksProvider = FutureProvider.autoDispose<PickDay>((ref) => ref.watch(picksRepositoryProvider).today());
