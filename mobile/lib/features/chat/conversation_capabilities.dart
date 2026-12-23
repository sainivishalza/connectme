import '../../core/features.dart';
import 'data/chat_models.dart';

/// Everything the chat menu can offer. The screen turns each one into a row
/// (label, icon, what it does); whether a conversation offers it is decided here.
enum ChatMenuAction { reveal, gift, verify, search, starred, gallery, theme, games, burn, ideas, party, mlt, wyr, wingman, delete, unmatch, block, plan, report }

/// What may be sent in a kind of conversation, and whether it has a security
/// code. It depends only on whether the chat is a group, so the controller (which
/// makes the messages) can enforce it without knowing who is in the conversation,
/// and the screen is told the same thing through [ConversationCapabilities].
class SendPolicy {
  const SendPolicy.forKind({required bool isGroup})
      : canSendViewOnce = !isGroup,
        canSendCards = !isGroup,
        hasSecurityCode = !isGroup,
        blocksSendOnKeyChange = !isGroup;

  /// One to one, a changed key stops sending until it is reviewed. In a group
  /// the others can still be written to, and the changed member gets nothing.
  final bool blocksSendOnKeyChange;

  /// View-once photos, videos and voice notes. Not in groups: "once" would mean
  /// "once for whoever looks first". The server refuses it too.
  final bool canSendViewOnce;

  /// Date invites and polls, and answers to them. The server cannot see these (they
  /// travel encrypted), so only the app can refuse them.
  final bool canSendCards;

  /// A safety number to compare. Group chats have none (decision 248).
  final bool hasSecurityCode;
}

/// What a conversation allows: the menu, what may be sent, which banners show.
///
/// Before this, the chat screen worked it out in about twenty places from four
/// facts (is it a group, is the other person anonymous, is it a Random chat that
/// can still end, is there a person to block or report), so a rule such as "a
/// group chat has no security code" (decision 248) lived in an `if` inside a
/// menu. Now there is one place that says it, and the screen only renders.
///
/// Reveal and the voice step are about who may see whom, which `matching`
/// decides on the server; here they are only inputs ("is this chat anonymous?").
class ConversationCapabilities {
  const ConversationCapabilities._({
    required this.menu,
    required this.canSendViewOnce,
    required this.canSendCards,
    required this.canCall,
    required this.hasSecurityCode,
    required this.opensTruthOrDare,
    required this.showsRiskWarning,
    required this.showsStagedReveal,
    required this.showsRandomCountdown,
    required this.emptyChatNote,
    required this.keyChangedTitle,
  });

  /// [conv] is null while the conversation list has not loaded; [isGroup] comes
  /// from the route, so it is known before then.
  factory ConversationCapabilities.of(Conversation? conv, {required bool isGroup, required Features features}) {
    final direct = !isGroup;
    final policy = SendPolicy.forKind(isGroup: isGroup);
    final anonymous = conv?.anonymous == true;
    final hasPeer = conv?.peerRef != null;
    final randomChat = conv?.randomExpiresAt != null;
    final pairing = conv?.peerIsPairing ?? false;
    return ConversationCapabilities._(
      menu: [
        if (direct && anonymous) ChatMenuAction.reveal,
        // A pairing's alias names the pairing, not a profile, so it cannot be given a gift.
        if (direct && hasPeer && !pairing) ChatMenuAction.gift,
        if (policy.hasSecurityCode) ChatMenuAction.verify,
        ChatMenuAction.search,
        if (features.allows('games')) ChatMenuAction.starred,
        ChatMenuAction.gallery,
        ChatMenuAction.theme,
        ChatMenuAction.games,
        ChatMenuAction.burn,
        if (isGroup) ...[ChatMenuAction.ideas, ChatMenuAction.party, ChatMenuAction.mlt, ChatMenuAction.wyr, ChatMenuAction.wingman],
        ChatMenuAction.delete,
        if (direct) ChatMenuAction.unmatch,
        if (direct && hasPeer) ChatMenuAction.block,
        if (direct) ChatMenuAction.plan,
        if (direct && hasPeer) ChatMenuAction.report,
      ],
      canSendViewOnce: policy.canSendViewOnce,
      canSendCards: policy.canSendCards,
      canCall: direct && !randomChat && features.allows('calls'),
      hasSecurityCode: policy.hasSecurityCode,
      opensTruthOrDare: direct,
      showsRiskWarning: direct,
      showsStagedReveal: direct && anonymous,
      showsRandomCountdown: randomChat,
      emptyChatNote: isGroup
          ? 'Messages are end-to-end encrypted. Only members of this group can read them.'
          : 'Messages are end-to-end encrypted. Only the two of you can read them.',
      keyChangedTitle: isGroup ? "A member's security key changed" : 'Their security key changed',
    );
  }

  /// The menu rows, in order.
  final List<ChatMenuAction> menu;

  /// View-once photos, videos and voice notes. Not in groups: one key per
  /// message cannot be promised to a whole group.
  final bool canSendViewOnce;

  /// Date invites and polls.
  final bool canSendCards;

  /// The voice and video call buttons.
  final bool canCall;

  /// A safety number to compare. Group chats have none (decision 248).
  final bool hasSecurityCode;

  /// A link that opens straight into Truth or Dare.
  final bool opensTruthOrDare;

  /// The warning on messages that look like scams or pressure.
  final bool showsRiskWarning;

  /// The voice step and reveal timer of an anonymous match.
  final bool showsStagedReveal;

  /// "Ends in 8 min" for a Random chat that disappears unless both keep it.
  final bool showsRandomCountdown;

  /// Who can read the chat, said before the first message.
  final String emptyChatNote;

  /// The warning when someone's identity key is no longer the trusted one.
  final String keyChangedTitle;
}
