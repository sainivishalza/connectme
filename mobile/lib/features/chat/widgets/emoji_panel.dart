import 'package:material_ui/material_ui.dart';

/// Emoji grouped the way people look for them. Every one is a single, widely
/// supported character (no skin-tone or joined sequences), so they render the
/// same on every phone the app runs on.
const emojiGroups = <String, List<String>>{
  'Smileys': [
    '😀', '😃', '😄', '😁', '😆', '😅', '😂', '🤣', '🥲', '😊', '😇', '🙂', '🙃', '😉', '😌', '😍', '🥰', '😘', '😗', '😙', '😚', '😋', '😛', '😜', '🤪', '😝', '🤑', '🤗', '🤭', '🤫', '🤔', '🤐', '🤨', '😐', '😑', '😶', '😏', '😒', '🙄', '😬', '🤥', '😔', '😪', '🤤', '😴', '😷', '🤒', '🤕', '🤢', '🤮', '🥵', '🥶', '🥴', '😵', '🤯', '🤠', '🥳', '😎', '🤓', '🧐', '😕', '😟', '🙁', '😮', '😯', '😲', '😳', '🥺', '😦', '😧', '😨', '😰', '😥', '😢', '😭', '😱', '😖', '😣', '😞', '😓', '😩', '😫', '🥱', '😤', '😡', '😠', '🤬', '😈', '👿', '💀', '💩', '🤡', '👻', '👽', '🤖',
  ],
  'Love': [
    '❤', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '🤎', '💔', '❣', '💕', '💞', '💓', '💗', '💖', '💘', '💝', '💟', '💋', '😍', '🥰', '😘', '💌', '🌹', '🥀', '💐', '🌷', '🌸', '💍', '💎', '🍫', '🍷', '🥂', '🔥', '✨', '💫', '⭐', '🌟', '💯',
  ],
  'Hands': [
    '👍', '👎', '👌', '✌', '🤞', '🤟', '🤘', '🤙', '👈', '👉', '👆', '👇', '☝', '✋', '🤚', '🖐', '👋', '🤝', '🙏', '👏', '🙌', '👐', '🤲', '💪', '✍', '🤳', '💅', '👀', '👅', '👄', '🧠',
  ],
  'Fun': [
    '🎉', '🎊', '🎈', '🎁', '🎂', '🍰', '🥳', '🎶', '🎵', '🎤', '🎧', '🎬', '🎮', '🎯', '🎲', '⚽', '🏀', '🏈', '⚾', '🎾', '🏐', '🏓', '🏆', '🥇', '🎸', '🎹', '🎨', '📸', '🎥', '📚', '✈', '🚗', '🏖', '🏝', '⛰', '🌅', '🌃', '🌈', '☀', '🌙', '⛄', '☕', '🍕', '🍔', '🍟', '🌮', '🍣', '🍜', '🍦', '🍩', '🍪', '🍿', '🍺', '🍻', '🥃', '🍸', '🍹', '🍾',
  ],
  'Nature': [
    '🐶', '🐱', '🐭', '🐹', '🐰', '🦊', '🐻', '🐼', '🐨', '🐯', '🦁', '🐮', '🐷', '🐸', '🐵', '🙈', '🙉', '🙊', '🐔', '🐧', '🐦', '🦄', '🐝', '🦋', '🐢', '🐬', '🐳', '🦈', '🌲', '🌴', '🌵', '🌻', '🌼', '🍀', '🍁', '🌊', '⚡', '❄', '☔', '☁',
  ],
};

/// Recently used emoji, newest first. Kept for the life of the app only.
final List<String> _recent = [];

/// A panel of emoji to tap, in the space the keyboard would take. [onPick]
/// receives the emoji; [onBackspace] removes the last character.
class EmojiPanel extends StatefulWidget {
  const EmojiPanel({super.key, required this.onPick, required this.onBackspace, this.height = 260});
  final void Function(String emoji) onPick;
  final VoidCallback onBackspace;
  final double height;

  @override
  State<EmojiPanel> createState() => _EmojiPanelState();
}

class _EmojiPanelState extends State<EmojiPanel> {
  late String _group = _recent.isEmpty ? emojiGroups.keys.first : 'Recent';

  List<String> get _items => _group == 'Recent' ? _recent : emojiGroups[_group]!;

  void _pick(String e) {
    _recent
      ..remove(e)
      ..insert(0, e);
    if (_recent.length > 24) _recent.removeRange(24, _recent.length);
    widget.onPick(e);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tabs = [if (_recent.isNotEmpty) 'Recent', ...emojiGroups.keys];
    return SizedBox(
      key: const Key('emoji_panel'),
      height: widget.height,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      for (final g in tabs)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            key: Key('emoji_tab_$g'),
                            label: Text(g),
                            selected: g == _group,
                            onSelected: (_) => setState(() => _group = g),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                key: const Key('emoji_backspace'),
                tooltip: 'Delete',
                onPressed: widget.onBackspace,
                icon: const Icon(Icons.backspace_outlined),
              ),
            ],
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 46),
              itemCount: _items.length,
              itemBuilder: (_, i) => InkResponse(
                key: Key('emoji_${_items[i]}'),
                radius: 22,
                onTap: () => _pick(_items[i]),
                child: Center(child: Text(_items[i], style: t.textTheme.headlineSmall)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Inserts [text] where the cursor is (or at the end), keeping the cursor
/// after it. Emoji can be several UTF-16 units, so selection is by code unit.
void insertAtCursor(TextEditingController c, String text) {
  final v = c.value;
  final s = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
  final next = v.text.replaceRange(s.start, s.end, text);
  c.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: s.start + text.length));
}

/// Deletes the character before the cursor, or the selection; a whole emoji
/// goes at once.
void backspaceAtCursor(TextEditingController c) {
  final v = c.value;
  final s = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
  if (!s.isCollapsed) {
    c.value = TextEditingValue(text: v.text.replaceRange(s.start, s.end, ''), selection: TextSelection.collapsed(offset: s.start));
    return;
  }
  if (s.start == 0) return;
  final before = v.text.substring(0, s.start).characters.skipLast(1).toString();
  c.value = TextEditingValue(
    text: before + v.text.substring(s.start),
    selection: TextSelection.collapsed(offset: before.length),
  );
}
