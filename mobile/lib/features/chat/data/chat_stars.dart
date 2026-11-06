import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat_providers.dart' show secretStoreProvider;

/// The messages starred in one conversation. Stars are private to this phone:
/// the other person is never told, and nothing leaves the device.
final chatStarsProvider = AsyncNotifierProvider.family<ChatStars, Set<String>, String>(ChatStars.new);

class ChatStars extends AsyncNotifier<Set<String>> {
  ChatStars(this.convId);
  final String convId;
  static const maxStars = 500;
  String get _k => 'chat.stars.$convId';

  @override
  Future<Set<String>> build() async {
    try {
      final raw = await ref.read(secretStoreProvider).read(_k);
      if (raw == null) return {};
      return {for (final x in jsonDecode(raw) as List) x as String};
    } catch (_) {
      return {};
    }
  }

  /// Stars the message, or takes the star off. Returns whether it is starred now.
  Future<bool> toggle(String messageId) async {
    final cur = {...(state.value ?? await future)};
    final on = !cur.remove(messageId);
    if (on) {
      cur.add(messageId);
      // Keep the list bounded: the oldest stars go first (ids sort by time on the server).
      while (cur.length > maxStars) {
        cur.remove(cur.reduce((a, b) => a.compareTo(b) <= 0 ? a : b));
      }
    }
    state = AsyncData(cur);
    final s = ref.read(secretStoreProvider);
    if (cur.isEmpty) {
      await s.delete(_k);
    } else {
      await s.write(_k, jsonEncode(cur.toList()));
    }
    return on;
  }
}
