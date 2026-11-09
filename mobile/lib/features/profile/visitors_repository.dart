import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/models/json.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';

/// One person who opened your profile, and how recently.
class Visitor {
  const Visitor(this.profile, this.visited);

  final PublicProfile profile;

  /// 'today', 'week' or 'earlier'; never a time.
  final String visited;

  /// "Visited today" and so on, or '' for a step this app does not know.
  String get visitedText => switch (visited) {
    'today' => 'Visited today',
    'week' => 'Visited this week',
    'earlier' => 'Visited earlier',
    _ => '',
  };
}

/// The answer to "who visited me": [enabled] is false until you have chosen to
/// show visits yourself, and then there is nothing to list.
class VisitorsView {
  const VisitorsView({required this.enabled, required this.visitors});

  final bool enabled;
  final List<Visitor> visitors;

  factory VisitorsView.fromJson(Map<String, dynamic> j) => VisitorsView(
    enabled: jsonBool(j['enabled']),
    visitors: jsonMaps(j['results'])
        .map(
          (m) => Visitor(PublicProfile.fromJson(m), jsonString(m['visited'])),
        )
        .toList(),
  );
}

class VisitorsRepository {
  VisitorsRepository(this._api);
  final ApiClient _api;

  Future<VisitorsView> visitors() async =>
      VisitorsView.fromJson(await _api.getMap('/users/me/visitors'));

  Future<void> setShow(bool show) =>
      _api.put('/users/me/visits', body: {'show': show});
}

final visitorsRepositoryProvider = Provider<VisitorsRepository>(
  (ref) => VisitorsRepository(ref.watch(apiClientProvider)),
);

final visitorsProvider = FutureProvider.autoDispose<VisitorsView>(
  (ref) => ref.watch(visitorsRepositoryProvider).visitors(),
);
