import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features.dart';
import 'providers.dart';

/// Tells our own server which paywall or purchase step a member reached, so the
/// offers can be improved. First-party only: nothing goes to a third party.
///
/// Only fixed values can be sent (an event name, the screen, a plan or pack id);
/// the server refuses anything else, and does not collect at all unless an
/// admin has switched "Purchase analytics" on. This never shows an error or
/// slows anything down: a failure is dropped.
class Analytics {
  Analytics(this._ref);
  final Ref _ref;

  void track(String name, {String? source, String? item}) {
    unawaited(_send(name, source, item));
  }

  Future<void> _send(String name, String? source, String? item) async {
    try {
      final features = await _ref.read(featuresProvider.future);
      if (!features.allows('analytics')) return;
      await _ref.read(apiClientProvider).post('/analytics/events', body: {
        'name': name,
        'source': ?source,
        'item': ?item,
      });
    } catch (_) {
      // Counting must never disturb the member.
    }
  }
}

final analyticsProvider = Provider<Analytics>((ref) => Analytics(ref));

/// Reports an event once, when this part of the screen first appears.
class TrackView extends ConsumerStatefulWidget {
  const TrackView({super.key, required this.name, required this.source, required this.child});
  final String name;
  final String source;
  final Widget child;

  @override
  ConsumerState<TrackView> createState() => _TrackViewState();
}

class _TrackViewState extends ConsumerState<TrackView> {
  @override
  void initState() {
    super.initState();
    ref.read(analyticsProvider).track(widget.name, source: widget.source);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
