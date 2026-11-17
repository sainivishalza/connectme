import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/models/json.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';

/// One person whose path you crossed, and how long ago in three steps. Never a place,
/// a clock time or a count: the server does not send them.
class Crossing {
  const Crossing(this.profile, this.when);

  final PublicProfile profile;

  /// 'hours', 'day' or 'days'.
  final String when;

  /// The step in words, or '' for one this app does not know.
  String get whenText => switch (when) {
        'hours' => 'A few hours ago',
        'day' => 'Within the last day',
        'days' => 'A day or two ago',
        _ => '',
      };
}

/// The answer to "who crossed my path": [enabled] is false until you have turned it on
/// yourself, and then there is nothing to list.
class PathsView {
  const PathsView({required this.enabled, required this.crossings});

  final bool enabled;
  final List<Crossing> crossings;

  factory PathsView.fromJson(Map<String, dynamic> j) => PathsView(
        enabled: jsonBool(j['enabled']),
        crossings: [
          for (final m in jsonMaps(j['results']))
            // The server never sends an anonymous card here, and the app would not show one.
            if (!PublicProfile.fromJson(m).anonymous) Crossing(PublicProfile.fromJson(m), jsonString(m['when'])),
        ],
      );
}

class PathsRepository {
  PathsRepository(this._api);
  final ApiClient _api;

  Future<PathsView> view() async => PathsView.fromJson(await _api.getMap('/paths'));

  Future<void> setEnabled(bool on) => _api.put('/paths/me', body: {'enabled': on});
}

final pathsRepositoryProvider = Provider<PathsRepository>((ref) => PathsRepository(ref.watch(apiClientProvider)));

final pathsProvider = FutureProvider.autoDispose<PathsView>((ref) => ref.watch(pathsRepositoryProvider).view());
