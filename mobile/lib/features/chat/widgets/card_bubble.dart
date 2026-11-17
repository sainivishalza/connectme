import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../data/chat_models.dart';

/// A date invite: what, when, where, and the answer. The person it was sent
/// to gets Accept and Decline; the sender sees how it was answered.
class InviteCard extends StatelessWidget {
  const InviteCard({super.key, required this.message, required this.fg, required this.onAnswer, this.now});
  final ChatMessage message;
  final Color fg;

  /// Called with true to accept, false to decline.
  final void Function(bool yes)? onAnswer;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final c = message.card!;
    final at = DateTime.tryParse(c['at'] as String? ?? '')?.toLocal();
    final place = c['p'] as String? ?? '';
    final answer = message.answers[message.fromMe ? 'them' : 'me'];
    final past = at != null && at.isBefore(now ?? DateTime.now());
    final label = switch (answer) {
      'yes' => message.fromMe ? 'They accepted' : 'You accepted',
      'no' => message.fromMe ? 'They declined' : 'You declined',
      _ => past ? 'This date has passed' : (message.fromMe ? 'Waiting for their answer' : null),
    };
    return SizedBox(
      key: const Key('invite_card'),
      width: 230,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Icon(Icons.event_available_outlined, size: 18, color: fg),
            const SizedBox(width: 6),
            Flexible(child: Text('Date invite', overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 12))),
          ]),
          const SizedBox(height: 6),
          Text(c['t'] as String? ?? 'Date', style: TextStyle(color: fg, fontSize: 18, fontWeight: FontWeight.w700)),
          if (at != null) Text(DateFormat('EEE d MMM, h:mm a').format(at), key: const Key('invite_when'), style: TextStyle(color: fg)),
          if (place.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(children: [
                Icon(Icons.place_outlined, size: 15, color: fg),
                const SizedBox(width: 4),
                Flexible(child: Text(place, style: TextStyle(color: fg))),
              ]),
            ),
          const SizedBox(height: 8),
          if (label != null)
            Text(label, key: const Key('invite_status'), style: TextStyle(color: fg, fontWeight: FontWeight.w600))
          else
            _Answers(onAnswer: onAnswer),
        ],
      ),
    );
  }
}

/// Accept and Decline: side by side, or one above the other when the text is
/// large enough that they would not fit.
class _Answers extends StatelessWidget {
  const _Answers({required this.onAnswer});
  final void Function(bool yes)? onAnswer;

  @override
  Widget build(BuildContext context) {
    final accept = FilledButton(key: const Key('invite_accept'), onPressed: onAnswer == null ? null : () => onAnswer!(true), child: const Text('Accept'));
    final decline = OutlinedButton(key: const Key('invite_decline'), onPressed: onAnswer == null ? null : () => onAnswer!(false), child: const Text('Decline'));
    if (MediaQuery.textScalerOf(context).scale(14) > 20) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [accept, const SizedBox(height: 8), decline]);
    }
    return Row(children: [Expanded(child: accept), const SizedBox(width: 8), Expanded(child: decline)]);
  }
}

/// A quick poll. Each person has one vote, shown as a count per option.
class PollCard extends StatelessWidget {
  const PollCard({super.key, required this.message, required this.fg, required this.onVote});
  final ChatMessage message;
  final Color fg;
  final void Function(int index)? onVote;

  @override
  Widget build(BuildContext context) {
    final c = message.card!;
    final options = [for (final o in (c['o'] as List? ?? const [])) '$o'];
    final mine = message.answers['me'];
    final theirs = message.answers['them'];
    int votes(int i) => (mine == '$i' ? 1 : 0) + (theirs == '$i' ? 1 : 0);
    final total = (mine != null ? 1 : 0) + (theirs != null ? 1 : 0);
    return SizedBox(
      key: const Key('poll_card'),
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Icon(Icons.poll_outlined, size: 18, color: fg),
            const SizedBox(width: 6),
            Text('Poll', style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 12)),
          ]),
          const SizedBox(height: 6),
          Text(c['q'] as String? ?? '', style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (var i = 0; i < options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                key: Key('poll_opt_$i'),
                borderRadius: BorderRadius.circular(10),
                onTap: onVote == null ? null : () => onVote!(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: fg.withValues(alpha: mine == '$i' ? 0.9 : 0.35), width: mine == '$i' ? 2 : 1),
                  ),
                  child: Row(children: [
                    if (mine == '$i') Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.check_circle, size: 16, color: fg)),
                    Expanded(child: Text(options[i], style: TextStyle(color: fg))),
                    Text('${votes(i)}', key: Key('poll_count_$i'), style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
          Text(total == 0 ? 'No votes yet' : (total == 1 ? '1 vote' : '$total votes'), style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 12)),
        ],
      ),
    );
  }
}
