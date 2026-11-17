import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../data/chat_models.dart';
import '../voice/voice_bubble.dart';
import 'card_bubble.dart';

/// One chat message. Image attachments are loaded lazily through
/// [loadImage], which downloads and decrypts them.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    this.loadImage,
    this.onLongPress,
    this.onDoubleTap,
    this.onOpenMedia,
    this.onAnswer,
    this.showReadTicks = true,
    this.starred = false,
    this.joinsPrevious = false,
    this.joinsNext = false,
  });

  /// True when the message before / after is from the same person a moment
  /// earlier / later: the two sit closer and their joining corners are tightened.
  final bool joinsPrevious;
  final bool joinsNext;

  /// Whether [b] continues the run [a] started: the same person, on the same day,
  /// within three minutes.
  static bool sameRun(ChatMessage a, ChatMessage b) =>
      a.fromMe == b.fromMe &&
      a.kind != MsgKind.control &&
      b.kind != MsgKind.control &&
      a.createdAt.year == b.createdAt.year &&
      a.createdAt.month == b.createdAt.month &&
      a.createdAt.day == b.createdAt.day &&
      b.createdAt.difference(a.createdAt).abs() < const Duration(minutes: 3);

  /// Starred on this phone (shown as a small star by the time).
  final bool starred;

  /// Whether to show the double tick for "read" (off when the member turned read receipts off).
  final bool showReadTicks;

  /// Answers a card: true/false for an invite, the option number as text for a poll.
  final void Function(ChatMessage, String)? onAnswer;

  /// Opens a video, or a view-once photo or video, full screen.
  final void Function(ChatMessage)? onOpenMedia;

  /// Long-press opens the message menu (react, reply, copy, unsend).
  final VoidCallback? onLongPress;

  /// Double-tap sends a quick heart.
  final VoidCallback? onDoubleTap;

  final ChatMessage message;
  final Future<Uint8List> Function(ChatMessage)? loadImage;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final mine = message.fromMe;
    final bg = mine
        ? t.colorScheme.primary
        : t.colorScheme.surfaceContainerHighest;
    // Your messages carry the app's own light (coral to pink), so a thread reads
    // as two voices at a glance; theirs stay quiet.
    final fg = mine ? ModeLight.daylight.ink : t.colorScheme.onSurface;

    Widget body;
    switch (message.kind) {
      case MsgKind.text:
        body = Text(
          message.text,
          style: t.textTheme.bodyLarge?.copyWith(color: fg),
        );
      case MsgKind.image:
        body = message.viewOnce
            ? _ViewOnceTile(message: message, fg: fg, label: 'Photo', onOpen: onOpenMedia)
            : _Image(message: message, load: loadImage, fg: fg);
      case MsgKind.video:
        body = message.viewOnce
            ? _ViewOnceTile(message: message, fg: fg, label: 'Video', onOpen: onOpenMedia)
            : _VideoTile(message: message, onOpen: onOpenMedia);
      case MsgKind.voice:
        body = message.viewOnce
            ? _ViewOnceTile(message: message, fg: fg, label: 'Voice note', onOpen: onOpenMedia)
            : VoiceBubbleBody(message: message, load: loadImage, color: fg);
      case MsgKind.card:
        final answer = onAnswer;
        body = message.card?['k'] == 'poll'
            ? PollCard(message: message, fg: fg, onVote: answer == null || message.pending ? null : (i) => answer(message, '$i'))
            : InviteCard(message: message, fg: fg, onAnswer: answer == null || message.pending ? null : (yes) => answer(message, yes ? 'yes' : 'no'));
      case MsgKind.control:
        return const SizedBox.shrink(); // reactions and unsend notices are never bubbles
      case MsgKind.locked:
        body = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline,
              size: 16,
              color: fg.withValues(alpha: 0.7),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                message.text,
                style: TextStyle(
                  color: fg.withValues(alpha: 0.7),
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
        );
    }

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: onLongPress,
            onDoubleTap: onDoubleTap,
            child: _bubble(context, t, mine, bg, fg, body),
          ),
          if (message.reactions.isNotEmpty) _Reactions(reactions: message.reactions, mine: mine),
        ],
      ),
    );
  }

  Widget _bubble(BuildContext context, ThemeData t, bool mine, Color bg, Color fg, Widget body) {
    return Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        // Messages in a run sit close; a new run gets more room.
        margin: EdgeInsets.only(top: joinsPrevious ? 1.5 : 5, bottom: joinsNext ? 1.5 : 5),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          color: mine ? null : bg,
          gradient: mine ? ModeLight.daylight.gradient : null,
          // The side the bubble leans on keeps small corners where it joins its
          // neighbours (and at the foot, where the speech tail would be).
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(!mine && joinsPrevious ? 6 : 22),
            topRight: Radius.circular(mine && joinsPrevious ? 6 : 22),
            bottomLeft: Radius.circular(mine ? 22 : 6),
            bottomRight: Radius.circular(mine ? 6 : 22),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message.forwarded)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.forward, size: 13, color: fg.withValues(alpha: 0.7)),
                    const SizedBox(width: 3),
                    Text('Forwarded', key: const Key('forwarded_label'), style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: fg.withValues(alpha: 0.75))),
                  ]),
                ),
              ),
            if (message.replyToId != null && message.replyQuote.isNotEmpty) _QuoteBlock(text: message.replyQuote, fg: fg, mine: mine),
            Align(alignment: Alignment.centerLeft, child: body),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (message.burnAfterS > 0)
                  Icon(
                    Icons.local_fire_department,
                    size: 12,
                    color: fg.withValues(alpha: 0.7),
                  ),
                const SizedBox(width: 2),
                if (starred) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.star, key: const Key('star_mark'), size: 12, color: fg.withValues(alpha: 0.85))),
                if (message.edited)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text('edited', key: const Key('edited_label'), style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: fg.withValues(alpha: 0.75))),
                  ),
                Text(
                  _time(message.createdAt),
                  style: TextStyle(
                    fontSize: 11,
                    color: fg.withValues(alpha: 0.75),
                  ),
                ),
                if (mine) ...[
                  const SizedBox(width: 4),
                  Icon(
                    message.pending
                        ? Icons.schedule
                        : (message.readAt != null && showReadTicks
                              ? Icons.done_all
                              : Icons.done),
                    size: 12,
                    color: fg.withValues(alpha: 0.7),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
  }

  static String _time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

class _Image extends StatefulWidget {
  const _Image({required this.message, required this.load, required this.fg});
  final ChatMessage message;
  final Future<Uint8List> Function(ChatMessage)? load;
  final Color fg;
  @override
  State<_Image> createState() => _ImageState();
}

class _ImageState extends State<_Image> {
  Future<Uint8List>? _f;

  @override
  void initState() {
    super.initState();
    _f = widget.load?.call(widget.message);
  }

  @override
  Widget build(BuildContext context) {
    final f = _f;
    if (f == null) return Icon(Icons.image_outlined, color: widget.fg);
    return FutureBuilder<Uint8List>(
      future: f,
      builder: (c, s) {
        if (s.hasError) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.broken_image_outlined, color: widget.fg),
              const SizedBox(width: 6),
              Text('Photo unavailable', style: TextStyle(color: widget.fg)),
            ],
          );
        }
        if (!s.hasData) {
          return const SizedBox(
            width: 120,
            height: 120,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.memory(s.data!, width: 220, fit: BoxFit.cover),
        );
      },
    );
  }
}

/// A photo or video that can be opened once. Before that it is a button for
/// the person it was sent to and a status for the sender; afterwards only the
/// fact that it was opened remains.
class _ViewOnceTile extends StatelessWidget {
  const _ViewOnceTile({required this.message, required this.fg, required this.label, required this.onOpen});
  final ChatMessage message;
  final Color fg;
  final String label;
  final void Function(ChatMessage)? onOpen;

  @override
  Widget build(BuildContext context) {
    final opened = message.openedAt != null;
    final canOpen = !message.fromMe && !opened && !message.pending && onOpen != null;
    final status = opened ? 'Opened' : (message.fromMe ? 'Not opened yet' : 'Tap to view');
    final tile = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(opened ? Icons.check_circle_outline : Icons.looks_one_outlined, color: fg, size: 26),
        const SizedBox(width: 10),
        Flexible(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
            Text(status, key: const Key('view_once_status'), style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 12)),
          ],
        )),
      ],
    );
    if (!canOpen) return tile;
    return InkWell(
      key: const Key('view_once_tile'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => onOpen!(message),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2), child: tile),
    );
  }
}

/// A short clip: a play button and its length. The file is downloaded and
/// decrypted only when it is opened.
class _VideoTile extends StatelessWidget {
  const _VideoTile({required this.message, required this.onOpen});
  final ChatMessage message;
  final void Function(ChatMessage)? onOpen;

  @override
  Widget build(BuildContext context) {
    final s = int.tryParse(message.text) ?? 0;
    return InkWell(
      key: const Key('video_tile'),
      borderRadius: BorderRadius.circular(12),
      onTap: message.pending || onOpen == null ? null : () => onOpen!(message),
      child: Container(
        width: 200,
        height: 120,
        decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(12)),
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Icon(Icons.play_circle_fill, size: 52, color: Colors.white),
            if (s > 0)
              Positioned(
                right: 8,
                bottom: 6,
                child: Text('${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}', style: const TextStyle(color: Colors.white, fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }
}

/// The line quoted from the message being replied to.
class _QuoteBlock extends StatelessWidget {
  const _QuoteBlock({required this.text, required this.fg, required this.mine});
  final String text;
  final Color fg;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('reply_quote'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: fg.withValues(alpha: 0.6), width: 3)),
      ),
      child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: 0.85), fontSize: 13)),
    );
  }
}

/// Emoji under a bubble: one from each person at most.
class _Reactions extends StatelessWidget {
  const _Reactions({required this.reactions, required this.mine});
  final Map<String, String> reactions;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final emojis = [if (reactions['them'] != null) reactions['them']!, if (reactions['me'] != null) reactions['me']!];
    return Transform.translate(
      offset: const Offset(0, -6),
      child: Container(
        key: const Key('reactions'),
        margin: EdgeInsets.only(left: mine ? 0 : 12, right: mine ? 12 : 0),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: t.colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: t.colorScheme.outlineVariant),
        ),
        child: Text(emojis.join(' '), style: const TextStyle(fontSize: 15)),
      ),
    );
  }
}
