import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/data/chat_privacy.dart';

/// Read receipts and typing indicators, on or off.
class ChatPrivacyScreen extends ConsumerWidget {
  const ChatPrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(chatPrivacyProvider);
    final c = ref.read(chatPrivacyProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Chat privacy')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'These work both ways: if you turn one off, you stop seeing it from other people too.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('privacy_receipts'),
            title: const Text('Read receipts'),
            subtitle: const Text('Show the double tick when you have read a message. Messages with a disappearing timer still count as read, because the timer needs it.'),
            value: p.receipts,
            onChanged: c.setReceipts,
          ),
          SwitchListTile(
            key: const Key('privacy_typing'),
            title: const Text('Typing indicator'),
            subtitle: const Text('Let people see when you are typing'),
            value: p.typing,
            onChanged: c.setTyping,
          ),
        ],
      ),
    );
  }
}
