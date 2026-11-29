import 'package:material_ui/material_ui.dart';
import '../../../l10n/app_localizations.dart';

import '../../../core/models.dart';
import '../../follows/follow_button.dart';
import 'profile_actions.dart';
import 'profile_card.dart';

/// The whole profile in a sheet that slides up from the deck: all photos, the
/// facts, prompts, voice intro and video, with the same privacy the server
/// applied to the card.
Future<void> showProfileSheet(BuildContext context, PublicProfile profile, {Widget? actions, DecideCallback? onDecide}) {
  return showModalBottomSheet<void>(
    context: context, useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      minChildSize: 0.5,
      maxChildSize: 0.97,
      // The bar has its own space under the list, so it never covers a row.
      builder: (context, scroll) => Column(children: [
        Expanded(
          child: ListView(
            key: const Key('profile_sheet'),
            controller: scroll,
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              ProfileCard(profile: profile, flush: true),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (!profile.anonymous) ...[FollowButton(profile: profile), const SizedBox(height: 20)],
                  if (actions != null) ...[actions, const SizedBox(height: 20)],
                  SafetyRows(profile: profile),
                ]),
              ),
            ],
          ),
        ),
        if (onDecide != null) DecisionBar(onDecide: onDecide),
      ]),
    ),
  );
}

/// "Say something with your like": a one-line note that goes with the like.
/// The other person sees it next to your profile, and in the chat if you match.
class LikeWithNote extends StatefulWidget {
  const LikeWithNote({super.key, required this.profile, required this.onSend});
  final PublicProfile profile;

  /// [about] is "prompt:N" or "photo:N" when one was chosen, otherwise ''.
  final void Function(String note, String about) onSend;

  @override
  State<LikeWithNote> createState() => _LikeWithNoteState();
}

class _LikeWithNoteState extends State<LikeWithNote> {
  final _text = TextEditingController();
  String _about = '';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Widget _choice(String value, String key, String label) => ChoiceChip(
        key: Key(key),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        selected: _about == value,
        onSelected: (on) => setState(() => _about = on ? value : ''),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Say something with your like', style: t.textTheme.titleSmall),
          if (widget.profile.prompts.isNotEmpty || widget.profile.photos.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('What caught your eye?', style: t.textTheme.bodySmall),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (var i = 0; i < widget.profile.prompts.length && i < 3; i++) _choice('prompt:$i', 'about_prompt_$i', widget.profile.prompts[i].prompt),
              for (var i = 0; i < widget.profile.photos.length && i < 6; i++) _choice('photo:$i', 'about_photo_$i', 'Photo ${i + 1}'),
            ]),
          ],
          const SizedBox(height: 8),
          TextField(
            key: const Key('like_note'),
            controller: _text,
            maxLength: 140,
            decoration: const InputDecoration(hintText: 'Your hiking photo made me smile'),
            onChanged: (_) => setState(() {}),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              key: const Key('send_like_note'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor: t.colorScheme.secondary,
                foregroundColor: t.colorScheme.onSecondary,
              ),
              onPressed: _text.text.trim().isEmpty && _about.isEmpty ? null : () => widget.onSend(_text.text.trim(), _about),
              icon: const Icon(Icons.favorite),
              label: Text(AppLocalizations.of(context)?.sSendLike ?? 'Send like'),
            ),
          ),
        ]),
      ),
    );
  }
}
