import 'package:material_ui/material_ui.dart';
import '../../../l10n/app_localizations.dart';
import 'package:flutter/services.dart';

import '../chat_controller.dart' show ChatState;
import '../data/chat_models.dart';

/// The quick reactions offered on a message.
const quickReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// What the member chose from the message menu.
sealed class MessageAction {
  const MessageAction();
}

class ReactAction extends MessageAction {
  const ReactAction(this.emoji);
  final String emoji;
}

class ReplyAction extends MessageAction {
  const ReplyAction();
}

class UnsendAction extends MessageAction {
  const UnsendAction();
}

class EditAction extends MessageAction {
  const EditAction();
}

class PinAction extends MessageAction {
  const PinAction({required this.pin});
  final bool pin; // false = take the pin off
}

class ForwardAction extends MessageAction {
  const ForwardAction();
}

class StarAction extends MessageAction {
  const StarAction();
}

/// A sheet over a message: react with an emoji, reply, copy the text, or (on
/// your own messages) unsend it for everyone. Copy happens here; the rest are
/// returned for the chat to carry out.
Future<MessageAction?> showMessageMenu(BuildContext context, ChatMessage m, {bool pinned = false, bool starred = false, DateTime? now}) {
  final canEdit = m.fromMe && m.kind == MsgKind.text && (now ?? DateTime.now()).difference(m.createdAt) <= ChatState.editWindow;
  final canForward = (m.kind == MsgKind.text && m.text.isNotEmpty) || (m.kind == MsgKind.image && !m.viewOnce && m.mediaKey != null);
  return showModalBottomSheet<MessageAction>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (final e in quickReactions)
              InkResponse(
                key: Key('react_$e'),
                radius: 28,
                onTap: () => Navigator.pop(c, ReactAction(e)),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(e, style: TextStyle(fontSize: 30, fontWeight: m.reactions['me'] == e ? FontWeight.w900 : FontWeight.w400)),
                ),
              ),
          ]),
        ),
        const Divider(),
        ListTile(key: const Key('menu_reply'), leading: const Icon(Icons.reply), title: Text(AppLocalizations.of(context)?.sReply ?? 'Reply'), onTap: () => Navigator.pop(c, const ReplyAction())),
        if (m.kind == MsgKind.text && m.text.isNotEmpty)
          ListTile(
            key: const Key('menu_copy'),
            leading: const Icon(Icons.copy_outlined),
            title: Text(AppLocalizations.of(context)?.sCopy ?? 'Copy'),
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: m.text));
              if (c.mounted) Navigator.pop(c);
            },
          ),
        if (canEdit)
          ListTile(key: const Key('menu_edit'), leading: const Icon(Icons.edit_outlined), title: const Text('Edit'), onTap: () => Navigator.pop(c, const EditAction())),
        ListTile(
          key: const Key('menu_star'),
          leading: Icon(starred ? Icons.star : Icons.star_border),
          title: Text(starred ? 'Remove star' : 'Star'),
          onTap: () => Navigator.pop(c, const StarAction()),
        ),
        ListTile(
          key: const Key('menu_pin'),
          leading: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
          title: Text(pinned ? 'Unpin' : 'Pin to top'),
          onTap: () => Navigator.pop(c, PinAction(pin: !pinned)),
        ),
        if (canForward)
          ListTile(key: const Key('menu_forward'), leading: const Icon(Icons.forward_outlined), title: const Text('Forward'), onTap: () => Navigator.pop(c, const ForwardAction())),
        if (m.fromMe)
          ListTile(
            key: const Key('menu_unsend'),
            leading: Icon(Icons.undo, color: Theme.of(c).colorScheme.error),
            title: Text('Unsend for everyone', style: TextStyle(color: Theme.of(c).colorScheme.error)),
            onTap: () => Navigator.pop(c, const UnsendAction()),
          ),
      ])),
    ),
  );
}
