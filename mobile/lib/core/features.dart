import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// Which optional features this server has switched on. The server decides
/// (`GET /features`, flipped from the admin panel); the app only hides what is
/// off. Until the answer arrives, or if it cannot be fetched, the features that
/// ship switched on stay visible and the ones that ship off (live, audio,
/// video, investors) stay hidden: a missing screen is better than one that
/// would only fail, but a whole app of hidden tabs because of a bad connection
/// is worse.
class Features {
  const Features([this._on = _launchDefaults]);

  final Map<String, bool> _on;

  /// The state a fresh server starts in; mirrors backend/internal/featureflags.
  static const _launchDefaults = <String, bool>{
    'social': true,
    'communities': true,
    'forums': true,
    'follows': true,
    'groups': true,
    'random': true,
    'games': true,
    'quiz': true,
    'chapters': true,
    'levels': true,
    'sponsors': true,
    'calls': true,
  };

  factory Features.fromJson(Map<String, dynamic> j) => Features({
        for (final e in j.entries)
          if (e.value is bool) e.key: e.value as bool,
      });

  bool get live => allows('live');
  bool get audio => allows('audio');
  bool get video => allows('video');

  /// Is the feature named by a tile (or null for "always on") available?
  /// A feature the server did not mention is treated as off.
  bool allows(String? feature) => feature == null || (_on[feature] ?? false);
}

final featuresProvider = FutureProvider<Features>((ref) async {
  try {
    return Features.fromJson(await ref.watch(apiClientProvider).getMap('/features'));
  } catch (_) {
    return const Features();
  }
});

/// The current switches, or the launch defaults while they load.
extension FeaturesRef on WidgetRef {
  Features get features => watch(featuresProvider).value ?? const Features();
}
