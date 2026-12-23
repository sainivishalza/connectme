import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import '../../../l10n/app_localizations.dart';

import '../../random_chat/widgets/random_banner.dart';
import '../widgets/reveal_timer_banner.dart';
import '../widgets/risk_banner.dart';
import '../widgets/voice_step_banner.dart';
import '../data/safety_scan.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/theme/spacing.dart';
import '../../../shared/widgets/app_snack.dart';
import '../../../shared/widgets/avatar.dart';
import '../../../shared/widgets/states.dart';
import '../../discovery/discovery_repository.dart';
import '../../group_dates/groups_repository.dart';
import '../../payments/screens/payments_screens.dart';
import '../chat_controller.dart';
import '../conversation_capabilities.dart';
import '../data/chat_models.dart';
import '../data/chat_repository.dart';
import '../voice/voice_composer.dart';
import '../../games/widgets/games_sheet.dart';
import '../../../core/features.dart';
import '../../calls/calls_repository.dart';
import '../widgets/chat_sheets.dart';
import '../widgets/wingman_reply_sheet.dart';
import '../data/scam_check.dart';
import '../widgets/gif_picker.dart';
import '../widgets/attach_sheet.dart';
import '../widgets/card_sheets.dart';
import '../widgets/forward_sheet.dart';
import '../widgets/pin_bar.dart';
import '../data/chat_privacy.dart';
import '../data/chat_theme.dart';
import '../data/chat_stars.dart';
import '../widgets/emoji_panel.dart';
import 'media_viewer.dart';
import '../../../core/network/api_client.dart';
import '../widgets/message_bubble.dart';
import '../widgets/message_menu.dart';
import '../../games/widgets/game_join_line.dart';

/// The round send / voice button next to the message box, in the interface
/// accent, so it reads as the one thing to press.
ButtonStyle _composerAction(ColorScheme cs) => IconButton.styleFrom(
      backgroundColor: cs.secondary,
      foregroundColor: cs.onSecondary,
      fixedSize: const Size(48, 48),
    );

/// How far from the newest message (in pixels) before "jump to latest" appears.
const _jumpAfter = 400.0;

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    super.key,
    required this.convId,
    required this.isGroup,
    this.openGames = false,
    this.focusId,
  });

  /// A message to scroll to and highlight when the chat opens (from search).
  final String? focusId;
  final String convId;
  final bool isGroup;

  /// Masked Truth opens straight into the game sheet.
  final bool openGames;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _text = TextEditingController();
  final _composerFocus = FocusNode();
  bool _emoji = false;
  bool _recording = false;
  bool _voiceOnce = false; // the next voice note can be opened only once
  bool _hasText = false;
  ChatMessage? _replyTo; // the message the next text replies to
  final _scroll = ScrollController();
  final _focusKey = GlobalKey();
  String? _pendingFocus; // jump here once the messages are on screen
  bool _scrolledUp = false; // far enough from the newest message to offer a way back
  String? _dismissedRisk; // id of the message whose warning was dismissed
  String? _highlight;
  Timer? _highlightOff;
  Timer? _tick;
  Timer? _typingDebounce;
  bool _typingSent = false;

  ConvKey get _key => (id: widget.convId, group: widget.isGroup);

  /// What this conversation allows, worked out in build() and read by the handlers.
  late ConversationCapabilities _caps;

  @override
  void initState() {
    super.initState();
    _pendingFocus = widget.focusId;
    // The list runs newest-first, so offset 0 is the latest message.
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final away = _scroll.offset > _jumpAfter;
      if (away != _scrolledUp && mounted) setState(() => _scrolledUp = away);
    });
    // Programmatic changes (icebreaker ideas, clearing after send) must update the
    // send/mic button too, not only typing.
    _text.addListener(() {
      final has = _text.text.trim().isNotEmpty;
      if (has != _hasText && mounted) setState(() => _hasText = has);
    });
    if (widget.openGames) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _caps.opensTruthOrDare) context.push('/td/${widget.convId}');
      });
    }
    // Re-evaluates burn timers, and only when some message can actually burn:
    // rebuilding the whole conversation every 2 seconds for nothing wastes
    // battery on long chats.
    _tick = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted) return;
      final msgs = ref.read(chatControllerProvider(_key)).value?.messages ?? const <ChatMessage>[];
      if (msgs.any((m) => m.burnAfterS > 0)) setState(() {});
    });
  }

  @override
  void dispose() {
    _highlightOff?.cancel();
    _scroll.dispose();
    _tick?.cancel();
    _typingDebounce?.cancel();
    _text.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  Conversation? _conv() => ref
      .watch(conversationsProvider)
      .maybeWhen(
        data: (l) => l.where((c) => c.id == widget.convId).firstOrNull,
        orElse: () => null,
      );

  void _onChanged(String v) {
    final c = ref.read(chatControllerProvider(_key).notifier);
    if (!_typingSent && v.isNotEmpty) {
      _typingSent = true;
      c.typing(true);
    }
    _typingDebounce?.cancel();
    _typingDebounce = Timer(const Duration(seconds: 2), () {
      _typingSent = false;
      c.typing(false);
    });
  }

  Future<void> _send() async {
    final t = _text.text;
    if (t.trim().isEmpty) return;
    final replyTo = _replyTo;
    _text.clear();
    setState(() => _replyTo = null);
    await guarded(
      context,
      () => ref.read(chatControllerProvider(_key).notifier).sendText(t, replyTo: replyTo),
    );
  }

  /// Scrolls to a message and highlights it for a moment. The list is built
  /// lazily and bubbles differ in height, so this feels its way: it jumps to an
  /// estimate and then works outwards until the message is on screen.
  Future<void> _jumpTo(String id, List<ChatMessage> msgs) async {
    final idx = msgs.indexWhere((m) => m.id == id);
    if (idx < 0) {
      if (mounted) showMessage(context, 'That message is no longer available');
      return;
    }
    setState(() => _highlight = id);
    _highlightOff?.cancel();
    _highlightOff = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _highlight = null);
    });
    final fromEnd = msgs.length - 1 - idx;
    final guess = fromEnd * 72.0;
    for (var i = 0; i < 40 && mounted && _scroll.hasClients; i++) {
      final step = ((i + 1) ~/ 2) * 260.0 * (i.isOdd ? 1 : -1);
      _scroll.jumpTo((guess + step).clamp(0.0, _scroll.position.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
      final ctx = _focusKey.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(ctx, alignment: 0.5, duration: const Duration(milliseconds: 250));
        return;
      }
    }
  }

  Future<void> _messageMenu(ChatMessage m) async {
    if (m.kind == MsgKind.locked || m.pending) return;
    final ctrl = ref.read(chatControllerProvider(_key).notifier);
    final pinnedId = ref.read(chatControllerProvider(_key)).value?.pinned(DateTime.now())?.id;
    final starred = ref.read(chatStarsProvider(widget.convId)).value?.contains(m.id) ?? false;
    final action = await showMessageMenu(context, m, pinned: pinnedId == m.id, starred: starred);
    if (action == null || !mounted) return;
    switch (action) {
      case StarAction():
        await ref.read(chatStarsProvider(widget.convId).notifier).toggle(m.id);
      case EditAction():
        final t = await showEditDialog(context, m);
        if (t == null || t.trim() == m.text.trim() || !mounted) return;
        await guarded(context, () => ctrl.edit(m, t));
      case PinAction(:final pin):
        await guarded(context, () => pin ? ctrl.pin(m) : ctrl.unpin());
      case ForwardAction():
        await _forward(m);
      case ReactAction(:final emoji):
        await guarded(context, () => ctrl.react(m, emoji));
      case ReplyAction():
        setState(() => _replyTo = m);
      case UnsendAction():
        await guarded(context, () => ctrl.unsend(m));
    }
  }

  /// Passes a text or photo on to another chat, marked as forwarded.
  Future<void> _forward(ChatMessage m) async {
    final target = await showForwardSheet(context, excludeId: widget.convId);
    if (target == null || !mounted) return;
    final src = ref.read(chatControllerProvider(_key).notifier);
    final key = (id: target.id, group: target.isGroup);
    await guarded(context, () async {
      final other = ref.read(chatControllerProvider(key).notifier);
      await ref.read(chatControllerProvider(key).future);
      if (m.kind == MsgKind.image) {
        await other.sendImage(await src.openAttachment(m), mime: m.mime ?? 'image/jpeg', forwarded: true);
      } else {
        await other.sendText(m.text, forwarded: true);
      }
      if (mounted) showMessage(context, 'Forwarded to ${target.title}');
    });
  }

  Future<void> _answer(ChatMessage m, String value) {
    final ctrl = ref.read(chatControllerProvider(_key).notifier);
    if (m.card?['k'] == 'poll') return guarded(context, () => ctrl.vote(m, int.parse(value)));
    return guarded(context, () => ctrl.answerInvite(m, yes: value == 'yes'));
  }

  /// The pinned message, if there is one, as a bar above the conversation.
  List<Widget> _pinBar(ChatState? s) {
    final p = s?.pinned(DateTime.now());
    if (p == null) return const [];
    final ctrl = ref.read(chatControllerProvider(_key).notifier);
    return [
      PinBar(
        message: p,
        excerpt: ChatController.excerpt(p),
        onTap: () => _jumpTo(p.id, s!.visible(DateTime.now())),
        onClose: () => guarded(context, ctrl.unpin),
      ),
    ];
  }

  Future<void> _call({required bool video}) async {
    await guarded(context, () async {
      final started = await ref
          .read(callsRepositoryProvider)
          .start(widget.convId, video: video);
      if (mounted) context.push('/call', extra: started);
    });
  }

  /// Largest clip the server accepts (see chat.MaxVideoBytes).
  static const _maxClipBytes = 24 << 20;

  Future<void> _attach() async {
    final choice = await showAttachSheet(context, canViewOnce: _caps.canSendViewOnce, canCards: _caps.canSendCards);
    if (choice == null || !mounted) return;
    final picker = ImagePicker();
    final ctrl = ref.read(chatControllerProvider(_key).notifier);
    switch (choice.kind) {
      case AttachKind.gif:
        await _gif();
      case AttachKind.invite:
        final d = await showInviteSheet(context);
        if (d == null || !mounted) return;
        await guarded(context, () => ctrl.sendInvite(title: d.title, at: d.at, place: d.place));
      case AttachKind.poll:
        final d = await showPollSheet(context);
        if (d == null || !mounted) return;
        await guarded(context, () => ctrl.sendPoll(d.question, d.options));
      case AttachKind.photo:
      case AttachKind.camera:
        final x = await picker.pickImage(
          source: choice.kind == AttachKind.camera ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 1600,
          imageQuality: 85,
        );
        if (x == null || !mounted) return;
        final bytes = await x.readAsBytes();
        if (!mounted) return;
        await guarded(context, () => ctrl.sendImage(bytes, mime: x.mimeType ?? 'image/jpeg', viewOnce: choice.viewOnce));
      case AttachKind.video:
      case AttachKind.recordVideo:
        final x = await picker.pickVideo(
          source: choice.kind == AttachKind.recordVideo ? ImageSource.camera : ImageSource.gallery,
          maxDuration: const Duration(seconds: 30),
        );
        if (x == null || !mounted) return;
        final bytes = await x.readAsBytes();
        if (!mounted) return;
        if (bytes.length > _maxClipBytes) {
          showMessage(context, 'That clip is too large. Keep it under 24 MB (about 30 seconds).');
          return;
        }
        final seconds = await _clipSeconds(x.path);
        if (!mounted) return;
        await guarded(context, () => ctrl.sendVideo(bytes, seconds: seconds, mime: x.mimeType ?? 'video/mp4', viewOnce: choice.viewOnce));
    }
  }

  /// The clip's length in whole seconds, or 0 if the device cannot say.
  Future<int> _clipSeconds(String path) async {
    if (kIsWeb) return 0;
    final c = VideoPlayerController.file(File(path));
    try {
      await c.initialize();
      return c.value.duration.inSeconds;
    } catch (_) {
      return 0;
    } finally {
      await c.dispose();
    }
  }

  /// Opens a video, or a view-once photo or video. A view-once file is
  /// marked opened as soon as it is decrypted, so it cannot be opened twice.
  Future<void> _openMedia(ChatMessage m) async {
    final ctrl = ref.read(chatControllerProvider(_key).notifier);
    try {
      final bytes = m.viewOnce ? await ctrl.openViewOnce(m) : await ctrl.openAttachment(m);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => MediaViewer(
          bytes: bytes,
          video: m.kind == MsgKind.video,
          viewOnce: m.viewOnce,
          voiceMime: m.kind == MsgKind.voice ? (m.mime ?? 'audio/mp4') : null,
          voiceSeconds: int.tryParse(m.text) ?? 0,
        ),
      ));
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.status == 404 ? 'This has already been opened.' : e.message);
    } catch (_) {
      if (mounted) showMessage(context, "Couldn't open it. Check your connection and try again.");
    }
  }

  void _toggleEmoji() {
    if (_emoji) {
      setState(() => _emoji = false);
      _composerFocus.requestFocus();
    } else {
      _composerFocus.unfocus();
      setState(() => _emoji = true);
    }
  }

  /// A small tool inside the message field.
  Widget _pillButton({
    required Key key,
    required String tooltip,
    required VoidCallback onPressed,
    required IconData icon,
    IconData? selectedIcon,
    bool selected = false,
  }) =>
      IconButton(
        key: key,
        tooltip: tooltip,
        isSelected: selected,
        onPressed: onPressed,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: EdgeInsets.zero,
        icon: Icon(icon),
        selectedIcon: selectedIcon == null ? null : Icon(selectedIcon),
      );

  Future<void> _gif() async {
    final bytes = await showGifPicker(context);
    if (bytes == null || !mounted) return;
    await guarded(
      context,
      () => ref.read(chatControllerProvider(_key).notifier).sendImage(bytes, mime: 'image/gif'),
    );
  }

  /// Shows the safety number for this chat, and, when the other person's key
  /// changed, lets the person accept the new key after reviewing it.
  Future<void> _verify() async {
    final ctrl = ref.read(chatControllerProvider(_key).notifier);
    final number = await ctrl.safetyNumber();
    if (!mounted) return;
    final changed = ref.read(chatControllerProvider(_key)).value?.identityChanged == true;
    final trust = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(AppLocalizations.of(context)?.sVerifySecurity ?? 'Verify security'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!_caps.hasSecurityCode) ...[
              Text('${_caps.keyChangedTitle}.', style: Theme.of(c).textTheme.titleSmall?.copyWith(color: Theme.of(c).colorScheme.error)),
              const SizedBox(height: 8),
              const Text('This is normal if someone reinstalled the app. If you did not expect it, ask the group before you trust it: group chats have no security code to compare. Until you trust it, you cannot read their new messages and the new key gets nothing of yours.'),
            ] else ...[
            if (changed) ...[
              Text('Their security key changed.', style: Theme.of(c).textTheme.titleSmall?.copyWith(color: Theme.of(c).colorScheme.error)),
              const SizedBox(height: 6),
              const Text('This is normal if they reinstalled the app. If you did not expect it, ask them to confirm the number below before you trust it.'),
              const SizedBox(height: 12),
            ],
            if (number == null)
              const Text('There is no secure session with this person yet. Send or receive a message first.')
            else ...[
              const Text('If you and your match see the same number, nobody is listening in between. Compare it in person or over another channel.'),
              const SizedBox(height: 12),
              SelectableText(number, key: const Key('safety_number'), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()], fontSize: 18, height: 1.6)),
            ],
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(AppLocalizations.of(context)?.sClose ?? 'Close')),
          if (changed) FilledButton(key: const Key('trust_new_key'), onPressed: () => Navigator.pop(c, true), child: Text(AppLocalizations.of(context)?.sTrustTheNewKey ?? 'Trust the new key')),
        ],
      ),
    );
    if (trust == true && mounted) await guarded(context, ctrl.trustNewKey);
  }

  /// How each menu action looks. Whether a conversation offers it is decided by
  /// [ConversationCapabilities]; this is only the label and the key tests use.
  static const _menuLook = <ChatMenuAction, (String, Key?)>{
    ChatMenuAction.reveal: ('Reveal myself', null),
    ChatMenuAction.gift: ('Send a gift', null),
    ChatMenuAction.verify: ('Verify security', null),
    ChatMenuAction.search: ('Search in chat', Key('menu_search')),
    ChatMenuAction.starred: ('Starred messages', Key('menu_starred')),
    ChatMenuAction.gallery: ('Photos and videos', Key('menu_gallery')),
    ChatMenuAction.theme: ('Chat theme', Key('menu_theme')),
    ChatMenuAction.games: ('Play a game', null),
    ChatMenuAction.burn: ('Disappearing messages', null),
    ChatMenuAction.ideas: ('Icebreaker ideas', null),
    ChatMenuAction.party: ('Play Truth or Dare', Key('play_party')),
    ChatMenuAction.mlt: ('Play Most likely to', Key('play_mlt')),
    ChatMenuAction.wyr: ('Play Would you rather', Key('play_wyr')),
    ChatMenuAction.wingman: ('Ask Wingman for a reply', Key('ask_wingman')),
    ChatMenuAction.delete: ('Delete conversation', null),
    ChatMenuAction.unmatch: ('Unmatch', null),
    ChatMenuAction.block: ('Block', null),
    ChatMenuAction.plan: ('Share my date plan', Key('menu_plan')),
    ChatMenuAction.report: ('Report', null),
  };

  PopupMenuItem<ChatMenuAction> _menuRow(ChatMenuAction a) {
    final (label, key) = _menuLook[a]!;
    return PopupMenuItem(key: key, value: a, child: Text(label));
  }

  Future<void> _menu(ChatMenuAction action, Conversation? conv) async {
    final repo = ref.read(discoveryRepositoryProvider);
    switch (action) {
      case ChatMenuAction.reveal:
        final mutual = await _try(() => repo.reveal(widget.convId));
        if (mutual == null || !mounted) return;
        showMessage(
          context,
          mutual
              ? 'You both revealed. Photos are now visible.'
              : 'Reveal sent. It unlocks when they reveal too.',
        );
        ref.invalidate(conversationsProvider);
      case ChatMenuAction.gift:
        if (conv?.peerRef != null) {
          await showGiftShop(context, ref, toRef: conv!.peerRef!);
        }
      case ChatMenuAction.starred:
        final id = await context.push<String>('/starred?conv=${widget.convId}&group=${widget.isGroup}');
        if (id != null && mounted) {
          await _jumpTo(id, ref.read(chatControllerProvider(_key)).value?.visible(DateTime.now()) ?? const []);
        }
      case ChatMenuAction.gallery:
        await context.push('/gallery?conv=${widget.convId}&group=${widget.isGroup}');
      case ChatMenuAction.theme:
        final cur = ref.read(chatWallpaperProvider(widget.convId)).value ?? 'none';
        final id = await showWallpaperSheet(context, current: cur);
        if (id != null) await ref.read(chatWallpaperProvider(widget.convId).notifier).choose(id);
      case ChatMenuAction.games:
        await showGamesSheet(
          context,
          matchId: widget.isGroup ? null : widget.convId,
          sendText: (text) =>
              ref.read(chatControllerProvider(_key).notifier).sendText(text),
        );
      case ChatMenuAction.search:
        final id = await context.push<String>('/search?conv=${widget.convId}');
        if (id != null && mounted) {
          final msgs = ref.read(chatControllerProvider(_key)).value?.visible(DateTime.now()) ?? const [];
          await _jumpTo(id, msgs);
        }
      case ChatMenuAction.verify:
        await _verify();
      case ChatMenuAction.burn:
        await _pickBurn();
      case ChatMenuAction.ideas:
        await _showIdeas();
      case ChatMenuAction.wingman:
        await _askWingman();
      case ChatMenuAction.wyr:
        context.push('/wyr/${widget.convId}');
      case ChatMenuAction.mlt:
        context.push('/mlt/${widget.convId}');
      case ChatMenuAction.party:
        context.push('/party/${widget.convId}');
      case ChatMenuAction.delete:
        if (await _confirm('Delete this conversation for everyone?') &&
            mounted) {
          final ok = await guarded(
            context,
            () => ref
                .read(chatControllerProvider(_key).notifier)
                .deleteConversation(),
          );
          if (ok && mounted) context.pop();
        }
      case ChatMenuAction.unmatch:
        if (await _confirm(
              'Unmatch? The chat will be removed for both of you.',
            ) &&
            mounted) {
          final ok = await guarded(context, () => repo.unmatch(widget.convId));
          if (ok && mounted) {
            ref.invalidate(conversationsProvider);
            context.pop();
          }
        }
      case ChatMenuAction.block:
        if (conv?.peerRef != null &&
            await _confirm(
              'Block this person? You will not see each other again.',
            ) &&
            mounted) {
          final ok = await guarded(context, () => repo.block(conv!.peerRef!));
          if (ok && mounted) {
            ref.invalidate(conversationsProvider);
            context.pop();
          }
        }
      case ChatMenuAction.report:
        await _report(conv);
      case ChatMenuAction.plan:
        context.push('/safety?match=${widget.convId}');
    }
  }

  Future<T?> _try<T>(Future<T> Function() f) async {
    try {
      return await f();
    } catch (e) {
      if (mounted) showError(context, e);
      return null;
    }
  }

  Future<bool> _confirm(String msg) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          content: Text(msg),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(AppLocalizations.of(context)?.sCancel ?? 'Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(AppLocalizations.of(context)?.sConfirm ?? 'Confirm'),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _pickBurn() async {
    final v = await pickBurnSeconds(context);
    if (v != null) ref.read(chatControllerProvider(_key).notifier).setBurn(v);
  }

  /// Opt-in: the member picks which recent messages go to the AI assistant.
  /// Chats are end-to-end encrypted, so nothing is shared unless they tap.
  Future<void> _askWingman() async {
    final recent = [
      for (final m in (ref.read(chatControllerProvider(_key)).value?.messages ?? const <ChatMessage>[]))
        if (m.kind == MsgKind.text && m.text.trim().isNotEmpty) m,
    ];
    final shown = recent.length > 8 ? recent.sublist(recent.length - 8) : recent;
    if (shown.isEmpty) {
      showMessage(context, 'Nothing to share yet. Send or receive a message first.');
      return;
    }
    final picked = await showModalBottomSheet<String>(
      context: context, useRootNavigator: true,
      isScrollControlled: true,
      builder: (c) => WingmanReplySheet(
        messages: shown,
        load: (lines) => ref.read(groupsRepositoryProvider).replyIdeas(widget.convId, lines),
      ),
    );
    if (picked != null && mounted) {
      _text.text = picked;
      _text.selection = TextSelection.collapsed(offset: picked.length);
    }
  }

  Future<void> _showIdeas() async {
    final s = await _try(
      () =>
          ref.read(groupsRepositoryProvider).suggestionsForMatch(widget.convId),
    );
    if (s == null || !mounted) return;
    await showModalBottomSheet<void>(
      context: context, useRootNavigator: true,
      builder: (c) => ListView(
        padding: const EdgeInsets.all(16),
        shrinkWrap: true,
        children: [
          Text('Icebreakers', style: Theme.of(context).textTheme.titleMedium),
          for (final i in s.icebreakers)
            ListTile(
              title: Text(i),
              onTap: () {
                _text.text = i;
                Navigator.pop(c);
              },
            ),
        ],
      ),
    );
  }

  /// A warning when the other person's latest messages look like a scam.
  /// Runs on this device on text it has already decrypted.
  List<Widget> _riskBanner(ChatState? s, Conversation? conv, ConversationCapabilities caps) {
    if (s == null || !caps.showsRiskWarning) return const [];
    final recent = s.visible(DateTime.now()).where((m) => !m.fromMe && m.kind == MsgKind.text && m.text.isNotEmpty).toList();
    for (final m in recent.reversed.take(15)) {
      final risk = SafetyScan.check(m.text);
      if (risk == null) continue;
      if (_dismissedRisk == m.id) return const [];
      return [
        RiskBanner(
          risk: risk,
          onDismiss: () => setState(() => _dismissedRisk = m.id),
          onReport: () => _menu(ChatMenuAction.report, conv),
          onBlock: () => _menu(ChatMenuAction.block, conv),
          onAiCheck: () => _aiCheck(s),
        ),
      ];
    }
    return const [];
  }

  /// Sends the last few text messages to the AI service for a closer look, but
  /// only after saying so: chats are end-to-end encrypted and these lines are
  /// the one thing that leaves the phone. They are not stored.
  Future<void> _aiCheck(ChatState s) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Look closer?'),
        content: const Text('The last few text messages in this chat will be sent once to our AI to check for scam patterns. They are not saved and nobody else sees them. Nothing else from this chat is sent.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(key: const Key('ai_confirm'), onPressed: () => Navigator.pop(c, true), child: const Text('Send these messages')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final lines = [
      for (final m in s.visible(DateTime.now()).where((m) => m.kind == MsgKind.text && m.text.isNotEmpty).toList().reversed.take(8).toList().reversed)
        (fromMe: m.fromMe, text: m.text.length > 300 ? m.text.substring(0, 300) : m.text),
    ];
    ScamCheckResult? r;
    final ok = await guarded(context, () async => r = await ref.read(scamCheckRepositoryProvider).check(widget.convId, lines));
    if (!ok || r == null || !mounted) return;
    final res = r!;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('ai_result'),
        title: Text(switch (res.risk) { 'high' => 'This looks risky', 'medium' => 'Be careful', _ => 'Nothing alarming found' }),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final sg in res.signals) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('- ${sg.text}')),
            const SizedBox(height: 6),
            Text(res.advice),
            const SizedBox(height: 8),
            const Text('This is a guide, not proof. It can miss scams and flag honest people.', style: TextStyle(fontSize: 12)),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _report(Conversation? conv) async {
    if (conv?.peerRef == null) return;
    final r = await pickReportReason(context);
    if (r == null || !mounted) return;
    final ok = await guarded(
      context,
      () => ref.read(discoveryRepositoryProvider).report(conv!.peerRef!, r),
    );
    if (ok && mounted) {
      showMessage(context, 'Thanks. Our team will review this.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final conv = _conv();
    final caps = _caps = ConversationCapabilities.of(conv, isGroup: widget.isGroup, features: ref.features);
    final chat = ref.watch(chatControllerProvider(_key));
    final ctrl = ref.read(chatControllerProvider(_key).notifier);
    final peer = widget.isGroup ? 'Group chat' : (conv?.title ?? 'Chat');

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          // A face next to the name, so you can tell at a glance whose chat this is.
          if (widget.isGroup)
            CircleAvatar(
              key: const Key('chat_avatar'),
              radius: 18,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Icon(Icons.groups, size: 20, color: Theme.of(context).colorScheme.onPrimaryContainer),
            )
          else
            Avatar(key: const Key('chat_avatar'), name: conv?.title, photoPath: conv?.photoPath, anonymous: conv?.anonymous ?? false, radius: 18),
          const SizedBox(width: Space.x3),
          Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(conv?.title ?? peer, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleLarge),
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (chat.value?.peerTyping != true)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(Icons.lock_outline, size: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              // Shrinks to the room the buttons leave, instead of being cut to "End-to-end enc...".
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    chat.value?.peerTyping == true ? 'typing…' : 'End-to-end encrypted',
                    maxLines: 1,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
            ]),
          ],
        )),
        ]),
        actions: [
          if (caps.canCall) ...[
            IconButton(
              key: const Key('call_audio'),
              tooltip: 'Voice call',
              icon: const Icon(Icons.call_outlined),
              onPressed: () => _call(video: false),
            ),
            IconButton(
              key: const Key('call_video'),
              tooltip: 'Video call',
              icon: const Icon(Icons.videocam_outlined),
              onPressed: () => _call(video: true),
            ),
          ],
          PopupMenuButton<ChatMenuAction>(
            key: const Key('chat_menu'),
            onSelected: (a) => _menu(a, conv),
            itemBuilder: (_) => [for (final a in caps.menu) _menuRow(a)],
          ),
        ],
      ),
      body: ChatWallpaperBackground(
        convId: widget.convId,
        child: Column(
        children: [
          if (caps.showsStagedReveal) VoiceStepBanner(conv: conv!),
          if (caps.showsStagedReveal) RevealTimerBanner(conv: conv!),
          if (caps.showsRandomCountdown)
            RandomBanner(
              convId: widget.convId,
              expiresAt: conv!.randomExpiresAt!,
              keptByMe: conv.randomKeptByMe,
              onEnded: () {
                ref.invalidate(conversationsProvider);
                if (mounted) Navigator.of(context).maybePop();
              },
            ),
          if (chat.value?.identityChanged == true)
            Material(
              key: const Key('key_changed_banner'),
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.gpp_maybe_outlined),
                title: Text(caps.keyChangedTitle),
                subtitle: const Text('This can happen when they reinstall the app, or if someone is interfering. Check before you continue.'),
                trailing: TextButton(onPressed: _verify, child: Text(AppLocalizations.of(context)?.sReview ?? 'Review')),
              ),
            ),
          if (caps.opensTruthOrDare) GameJoinLine(key: ValueKey('td_line_${widget.convId}'), matchId: widget.convId),
          ..._pinBar(chat.value),
          ..._riskBanner(chat.value, conv, caps),
          if (conv != null && (conv.theirOpeningNote.isNotEmpty || conv.myOpeningNote.isNotEmpty || aboutThing(conv.theirOpeningAbout).isNotEmpty || aboutThing(conv.myOpeningAbout).isNotEmpty))
            OpeningNotes(conv: conv),
          Expanded(
            child: Stack(children: [
            Positioned.fill(child: chat.when(
              loading: () => const Loader(),
              error: (e, _) => ErrorView(
                error: e,
                onRetry: () => ref.invalidate(chatControllerProvider(_key)),
              ),
              data: (s) {
                final msgs = s.visible(DateTime.now());
                if (_pendingFocus != null) {
                  final id = _pendingFocus!;
                  _pendingFocus = null;
                  WidgetsBinding.instance.addPostFrameCallback((_) => _jumpTo(id, msgs));
                }
                if (msgs.isEmpty) {
                  return EmptyState(
                    icon: Icons.lock_outline,
                    title: 'Say hello',
                    message: _caps.emptyChatNote,
                  );
                }
                return RefreshIndicator(
                  onRefresh: ctrl.refresh,
                  child: ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(12),
                    itemCount: msgs.length,
                    itemBuilder: (c, i) {
                      final idx = msgs.length - 1 - i;
                      final m = msgs[idx];
                      final startsDay = idx == 0 || !_sameDay(msgs[idx - 1].createdAt, m.createdAt);
                      final bubble = MessageBubble(
                        key: ValueKey(m.id),
                        message: m,
                        loadImage: ctrl.openAttachment,
                        onOpenMedia: _openMedia,
                        onAnswer: _answer,
                        showReadTicks: ref.watch(chatPrivacyProvider).receipts,
                        joinsPrevious: idx > 0 && MessageBubble.sameRun(msgs[idx - 1], m),
                        joinsNext: idx < msgs.length - 1 && MessageBubble.sameRun(m, msgs[idx + 1]),
                        starred: ref.watch(chatStarsProvider(widget.convId)).value?.contains(m.id) ?? false,
                        onLongPress: () => _messageMenu(m),
                        onDoubleTap: m.kind == MsgKind.locked || m.pending ? null : () => guarded(context, () => ctrl.react(m, '❤️')),
                      );
                      final shown = m.id == _highlight
                          ? KeyedSubtree(
                              key: _focusKey,
                              child: Container(
                                key: const Key('highlighted_message'),
                                decoration: BoxDecoration(color: Theme.of(context).colorScheme.tertiaryContainer.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(14)),
                                child: bubble,
                              ),
                            )
                          : bubble;
                      if (!startsDay) return shown;
                      return Column(children: [_DayLabel(day: m.createdAt), shown]);
                    },
                  ),
                );
              },
            )),
            if (_scrolledUp)
              Positioned(
                right: Space.x3,
                bottom: Space.x3,
                child: IconButton.filledTonal(
                  key: const Key('jump_latest'),
                  tooltip: 'Jump to latest message',
                  icon: const Icon(Icons.keyboard_arrow_down),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(48),
                    side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                  ),
                  onPressed: () {
                    final reduce = MediaQuery.disableAnimationsOf(context);
                    if (reduce) {
                      _scroll.jumpTo(0);
                    } else {
                      _scroll.animateTo(0, duration: Motion.base, curve: Motion.curve);
                    }
                  },
                ),
              ),
            ]),
          ),
          if ((chat.value?.burnAfterS ?? 0) > 0)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.tertiaryContainer,
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
              child: Text(
                'Messages disappear ${chat.value!.burnAfterS}s after they are read',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (_replyTo != null) _ReplyBar(message: _replyTo!, onClose: () => setState(() => _replyTo = null)),
          if (_voiceOnce && !_recording)
            Padding(
              key: const Key('voice_once_note'),
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
              child: Row(children: [
                Icon(Icons.looks_one, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(child: Text('Your next voice note can be played once', style: Theme.of(context).textTheme.bodySmall)),
                TextButton(key: const Key('voice_once_cancel'), onPressed: () => setState(() => _voiceOnce = false), child: const Text('Cancel')),
              ]),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: _recording
                  ? VoiceComposer(
                      onSend: (clip) {
                        final once = _voiceOnce;
                        if (mounted) setState(() => _voiceOnce = false);
                        return ref.read(chatControllerProvider(_key).notifier).sendVoice(clip, viewOnce: once);
                      },
                      onClose: () {
                        if (mounted) setState(() => _recording = false);
                      },
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // One rounded field with its tools inside, and one round button outside:
                        // the field keeps its room however narrow the screen or large the text.
                        Expanded(
                          child: Container(
                            key: const Key('composer_pill'),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(Radii.hero),
                              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                _pillButton(
                                  key: const Key('emoji'),
                                  tooltip: _emoji ? 'Keyboard' : 'Emoji',
                                  onPressed: _toggleEmoji,
                                  icon: _emoji ? Icons.keyboard_outlined : Icons.emoji_emotions_outlined,
                                ),
                                Expanded(
                                  child: TextField(
                                    key: const Key('composer'),
                                    controller: _text,
                                    focusNode: _composerFocus,
                                    onTap: () {
                                      if (_emoji) setState(() => _emoji = false);
                                    },
                                    minLines: 1,
                                    maxLines: 5,
                                    textCapitalization: TextCapitalization.sentences,
                                    decoration: const InputDecoration(
                                      hintText: 'Message',
                                      filled: false,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                                    ),
                                    onChanged: _onChanged,
                                    onSubmitted: (_) => _send(),
                                  ),
                                ),
                                if (!_hasText && caps.canSendViewOnce)
                                  _pillButton(
                                    key: const Key('once_toggle'),
                                    tooltip: _voiceOnce ? 'Next voice note: view once' : 'Voice note: keep',
                                    selected: _voiceOnce,
                                    onPressed: () => setState(() => _voiceOnce = !_voiceOnce),
                                    icon: Icons.looks_one_outlined,
                                    selectedIcon: Icons.looks_one,
                                  ),
                                _pillButton(
                                  key: const Key('attach'),
                                  tooltip: 'Photo, video, GIF and more',
                                  onPressed: _attach,
                                  icon: Icons.attach_file,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_hasText)
                          IconButton.filled(
                            key: const Key('send'),
                            tooltip: 'Send',
                            style: _composerAction(Theme.of(context).colorScheme),
                            onPressed: _send,
                            icon: const Icon(Icons.arrow_upward_rounded),
                          )
                        else
                          IconButton.filled(
                            key: const Key('voice'),
                            tooltip: 'Record a voice note',
                            style: _composerAction(Theme.of(context).colorScheme),
                            onPressed: () => setState(() => _recording = true),
                            icon: const Icon(Icons.mic),
                          ),
                      ],
                    ),
            ),
          ),
          if (_emoji && !_recording)
            EmojiPanel(
              onPick: (e) {
                insertAtCursor(_text, e);
                _onChanged(_text.text);
              },
              onBackspace: () {
                backspaceAtCursor(_text);
                _onChanged(_text.text);
              },
            ),
        ],
      ),
      ),
    );
  }
}

/// How the match started: the notes each person sent with their like. They are
/// kept on the server (a match did not exist yet to carry an encrypted
/// message), so they are shown here, apart from the encrypted conversation.
class OpeningNotes extends StatelessWidget {
  const OpeningNotes({super.key, required this.conv});
  final Conversation conv;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget quote(String who, String text) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$who: ', style: t.textTheme.labelMedium),
            TextSpan(text: text, style: t.textTheme.bodyMedium),
          ])),
        );
    return Container(
      key: const Key('opening_notes'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(Radii.control),
        border: Border.all(color: t.colorScheme.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('How it started', style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        if (aboutThing(conv.theirOpeningAbout).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${conv.title} liked your ${aboutThing(conv.theirOpeningAbout)}', style: t.textTheme.bodySmall)),
        if (conv.theirOpeningNote.isNotEmpty) quote(conv.title, conv.theirOpeningNote),
        if (aboutThing(conv.myOpeningAbout).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('You liked their ${aboutThing(conv.myOpeningAbout)}', style: t.textTheme.bodySmall)),
        if (conv.myOpeningNote.isNotEmpty) quote('You', conv.myOpeningNote),
      ]),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// "Today", "Yesterday" or a date, above the first message of each day.
class _DayLabel extends StatelessWidget {
  const _DayLabel({required this.day});
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = dayLabelText(day, DateTime.now(), MaterialLocalizations.of(context));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.x3),
      child: Center(
        child: Text(text, key: const Key('day_label'), style: Theme.of(context).textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
      ),
    );
  }
}

/// "Today", "Yesterday", or the date with the month spelled out ("Tue, Nov 3"),
/// plus the year when it is not this one. Never `3/11/2026`, which reads as two
/// different days depending on where you live.
String dayLabelText(DateTime day, DateTime now, MaterialLocalizations l) {
  if (_sameDay(day, now)) return 'Today';
  if (_sameDay(day, now.subtract(const Duration(days: 1)))) return 'Yesterday';
  final date = l.formatMediumDate(day);
  return day.year == now.year ? date : '$date, ${day.year}';
}

/// Above the composer while replying: what you are replying to, and a way out.
class _ReplyBar extends StatelessWidget {
  const _ReplyBar({required this.message, required this.onClose});
  final ChatMessage message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final quote = ChatController.excerpt(message);
    return Container(
      key: const Key('reply_bar'),
      color: t.colorScheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      child: Row(children: [
        Container(width: 3, height: 34, color: t.colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(message.fromMe ? 'Replying to yourself' : 'Replying', style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.primary)),
            Text(quote, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall),
          ]),
        ),
        IconButton(key: const Key('reply_cancel'), tooltip: 'Cancel reply', onPressed: onClose, icon: const Icon(Icons.close)),
      ]),
    );
  }
}
