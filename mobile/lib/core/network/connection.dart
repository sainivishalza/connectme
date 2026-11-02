import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// Whether the app can reach the server: true until a call fails for lack of a
/// connection. While it is false the app checks every few seconds and flips back
/// by itself, so the offline notice goes away without the person doing anything.
class ConnectionNotifier extends Notifier<bool> {
  Timer? _probe;

  /// How often to check for the connection while offline (a test shortens it).
  static Duration probeEvery = const Duration(seconds: 8);

  @override
  bool build() {
    ref.onDispose(() => _probe?.cancel());
    return true;
  }

  /// Called with the result of each call to the server.
  void report(bool reachable) {
    if (reachable == state) return;
    state = reachable;
    _probe?.cancel();
    _probe = reachable ? null : Timer.periodic(probeEvery, (_) => retry());
  }

  /// Checks right now (the Retry button).
  Future<void> retry() async {
    await ref.read(apiClientProvider).ping();
  }
}

final connectionProvider = NotifierProvider<ConnectionNotifier, bool>(ConnectionNotifier.new);
