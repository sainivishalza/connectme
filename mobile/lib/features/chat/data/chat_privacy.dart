import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat_providers.dart' show secretStoreProvider;

/// What this phone tells the other person about your use of a chat, and what it
/// shows of theirs. Both settings work in both directions: turn one off and you
/// stop seeing it from them too, so nobody gets to watch without being watched.
class ChatPrivacyState {
  const ChatPrivacyState({this.receipts = true, this.typing = true});

  /// Tell them when I have read their messages (and show when they read mine).
  final bool receipts;

  /// Tell them when I am typing (and show when they are).
  final bool typing;

  ChatPrivacyState copyWith({bool? receipts, bool? typing}) =>
      ChatPrivacyState(receipts: receipts ?? this.receipts, typing: typing ?? this.typing);
}

final chatPrivacyProvider = NotifierProvider<ChatPrivacy, ChatPrivacyState>(ChatPrivacy.new);

class ChatPrivacy extends Notifier<ChatPrivacyState> {
  static const _kReceipts = 'priv.receipts';
  static const _kTyping = 'priv.typing';

  /// Completes once the saved choices are loaded. Chats wait for it before
  /// sending anything, so a saved "off" is never ignored at start-up.
  Future<void> ready = Future.value();

  @override
  ChatPrivacyState build() {
    ready = _load();
    return const ChatPrivacyState();
  }

  Future<void> _load() async {
    try {
      final s = ref.read(secretStoreProvider);
      state = ChatPrivacyState(receipts: await s.read(_kReceipts) != '0', typing: await s.read(_kTyping) != '0');
    } catch (_) {
      // No keystore (a bare test): the defaults stand.
    }
  }

  Future<void> setReceipts(bool on) async {
    await ready; // the saved values must not land on top of this change
    state = state.copyWith(receipts: on);
    await ref.read(secretStoreProvider).write(_kReceipts, on ? '1' : '0');
  }

  Future<void> setTyping(bool on) async {
    await ready;
    state = state.copyWith(typing: on);
    await ref.read(secretStoreProvider).write(_kTyping, on ? '1' : '0');
  }
}
