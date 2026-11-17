import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/spacing.dart';
import '../../core/theme/tokens.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/avatar.dart';
import '../../shared/widgets/brand_hero.dart';
import '../../shared/widgets/reveal.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/states.dart';
import '../chat/data/chat_models.dart';
import '../chat/widgets/message_bubble.dart';

/// Whether the component gallery is reachable. On in debug builds, and in any
/// build made with `--dart-define=DESIGN_GALLERY=true` (the web preview used for
/// design review). Never on in a release build for members.
const designGalleryEnabled = kDebugMode || bool.fromEnvironment('DESIGN_GALLERY');

/// Every shared component and token in one scrolling page, in whichever theme
/// the app is showing. Reviewing a change here first keeps screens consistent:
/// if it looks right here, it looks right everywhere it is used.
class DesignGalleryScreen extends StatelessWidget {
  const DesignGalleryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sections = <(String, Widget)>[
      ('Brand', const _Brand()),
      ('Colour', const _Colours()),
      ('Visibility modes', const _Modes()),
      ('Type', const _Type()),
      ('Buttons and controls', const _Controls()),
      ('People', const _People()),
      ('Conversation', const _Conversation()),
      ('Loading, empty and error', const _States()),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Design')),
      // A plain column, not a lazy list: the gallery is short, and every section
      // should exist so it can be checked as a whole.
      body: SingleChildScrollView(
        key: const Key('design_gallery'),
        padding: const EdgeInsets.fromLTRB(Space.screen, Space.x2, Space.screen, Space.x12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, s) in sections.indexed)
              Reveal(
                index: i,
                child: _Section(title: s.$1, child: s.$2),
              ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.textTheme.headlineSmall),
          const SizedBox(height: Space.x2),
          Divider(color: t.colorScheme.outlineVariant),
          const SizedBox(height: Space.x4),
          child,
        ],
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();
  @override
  Widget build(BuildContext context) => const Center(child: BrandHero());
}

class _Colours extends StatelessWidget {
  const _Colours();

  static const _swatches = <(String, Color)>[
    ('midnight', Palette.midnight),
    ('porcelain', Palette.porcelain),
    ('paper', Palette.paper),
    ('mist', Palette.mist),
    ('slate', Palette.slate),
    ('night', Palette.night),
    ('nightRaised', Palette.nightRaised),
    ('nightLine', Palette.nightLine),
    ('nightText', Palette.nightText),
    ('nightMuted', Palette.nightMuted),
    ('danger', Palette.danger),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return LayoutBuilder(builder: (context, box) {
      // As many equal columns as fit, so the grid fills the row instead of
      // leaving a ragged gap on the right.
      final cols = (box.maxWidth / 92).floor().clamp(3, 6);
      final w = (box.maxWidth - (cols - 1) * Space.x3) / cols;
      return Wrap(
        spacing: Space.x3,
        runSpacing: Space.x4,
        children: [
          for (final (name, c) in _swatches)
            SizedBox(
              width: w,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  height: 56,
                  decoration: BoxDecoration(
                    color: c,
                    borderRadius: BorderRadius.circular(Radii.control),
                    border: Border.all(color: t.colorScheme.outlineVariant),
                  ),
                ),
                const SizedBox(height: Space.x1),
                Text(name, style: t.textTheme.labelSmall, overflow: TextOverflow.ellipsis),
                Text('#${c.toARGB32().toRadixString(16).substring(2).toUpperCase()}', style: t.textTheme.bodySmall),
              ]),
            ),
        ],
      );
    });
  }
}

class _Modes extends StatelessWidget {
  const _Modes();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final brightness = Theme.of(context).brightness;
    return Column(children: [
      for (final l in [ModeLight.daylight, ModeLight.dusk, ModeLight.lamplight])
        Padding(
          padding: const EdgeInsets.only(bottom: Space.x4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: 72,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: Space.x5),
              decoration: BoxDecoration(gradient: l.gradient, borderRadius: BorderRadius.circular(Radii.card)),
              child: Text(l.label, style: t.textTheme.headlineSmall?.copyWith(color: l.ink)),
            ),
            const SizedBox(height: Space.x2),
            Container(
              height: 28,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: Space.x4),
              decoration: BoxDecoration(gradient: l.wash(brightness), borderRadius: BorderRadius.circular(Radii.control)),
              child: Text('The wash: quiet, behind large areas', style: t.textTheme.labelSmall),
            ),
          ]),
        ),
    ]);
  }
}

class _Type extends StatelessWidget {
  const _Type();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget line(String name, TextStyle? s, String sample) => Padding(
          padding: const EdgeInsets.only(bottom: Space.x3),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: t.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            Text(sample, style: s),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      line('displaySmall (Gloock)', t.displaySmall, 'Isabelle, 29'),
      line('headlineMedium', t.headlineMedium, 'Who you are tonight'),
      line('headlineSmall', t.headlineSmall, 'Be seen only as much as you choose'),
      line('titleLarge (Figtree)', t.titleLarge, 'Your matches'),
      line('titleMedium', t.titleMedium, 'Dinner on Friday'),
      line('bodyLarge', t.bodyLarge, 'Photos are the hero: large, calm, and never crowded by chrome.'),
      line('bodyMedium', t.bodyMedium, 'A conversation starts with one line. Make it yours.'),
      line('bodySmall', t.bodySmall, 'Only you can see this.'),
      line('labelLarge', t.labelLarge, 'Send message'),
    ]);
  }
}

class _Controls extends StatefulWidget {
  const _Controls();
  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  bool _on = true;
  int _seg = 0;
  final _sel = {'Coffee'};

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AppButton(label: 'Send message', onPressed: () {}),
      const SizedBox(height: Space.x3),
      AppButton(label: 'Maybe later', outlined: true, onPressed: () {}),
      const SizedBox(height: Space.x3),
      const AppButton(label: 'Disabled', onPressed: null),
      const SizedBox(height: Space.x3),
      AppButton(label: 'Sending', busy: true, onPressed: () {}),
      const SizedBox(height: Space.x4),
      Wrap(spacing: Space.x2, crossAxisAlignment: WrapCrossAlignment.center, children: [
        TextButton(onPressed: () {}, child: const Text('Text button')),
        IconButton(onPressed: () {}, icon: const Icon(Icons.favorite_border), tooltip: 'Like'),
        IconButton(onPressed: () {}, icon: const Icon(Icons.close), tooltip: 'Pass'),
      ]),
      const SizedBox(height: Space.x2),
      Wrap(spacing: Space.x2, children: [
        for (final c in ['Coffee', 'Walk', 'Dinner', 'Museum'])
          FilterChip(label: Text(c), selected: _sel.contains(c), onSelected: (v) => setState(() => v ? _sel.add(c) : _sel.remove(c))),
      ]),
      const SizedBox(height: Space.x4),
      SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 0, label: Text('Open')),
          ButtonSegment(value: 1, label: Text('Incognito')),
          ButtonSegment(value: 2, label: Text('Hotel')),
        ],
        selected: {_seg},
        onSelectionChanged: (s) => setState(() => _seg = s.first),
      ),
      const SizedBox(height: Space.x4),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Read receipts'), value: _on, onChanged: (v) => setState(() => _on = v)),
      const SizedBox(height: Space.x2),
      const TextField(decoration: InputDecoration(labelText: 'Email')),
      const SizedBox(height: Space.x3),
      const TextField(decoration: InputDecoration(labelText: 'Password', errorText: 'Use at least 12 characters')),
    ]);
  }
}

class _People extends StatelessWidget {
  const _People();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget item(String label, Widget avatar) => Column(children: [avatar, const SizedBox(height: Space.x2), Text(label, style: t.textTheme.labelSmall)]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: Space.x5, runSpacing: Space.x4, children: [
        item('Open', const Avatar(name: 'Isabelle', radius: 30, mode: 'open')),
        item('Incognito', const Avatar(anonymous: true, radius: 30, mode: 'incognito')),
        item('Hotel', const Avatar(name: 'Marco', radius: 30, mode: 'hotel')),
        item('No mode', const Avatar(name: 'Zoe', radius: 30)),
      ]),
      const SizedBox(height: Space.x5),
      Card(
        child: ListTile(
          leading: const Avatar(name: 'Isabelle', radius: 22, mode: 'open'),
          title: const Text('Isabelle'),
          subtitle: const Text('Dinner on Friday?'),
          trailing: Text('21:04', style: t.textTheme.bodySmall),
        ),
      ),
    ]);
  }
}

class _Conversation extends StatelessWidget {
  const _Conversation();

  ChatMessage _m(String text, {bool mine = false, DateTime? read, bool edited = false, bool forwarded = false, Map<String, String> reactions = const {}}) =>
      ChatMessage(id: text, fromMe: mine, kind: MsgKind.text, createdAt: DateTime(2026, 1, 1, 21, 4), text: text, readAt: read, edited: edited, forwarded: forwarded, reactions: reactions);

  @override
  Widget build(BuildContext context) {
    final invite = ChatMessage(
      id: 'i',
      fromMe: false,
      kind: MsgKind.card,
      createdAt: DateTime(2026, 1, 1, 21, 5),
      card: {'k': 'invite', 't': 'Dinner', 'at': DateTime.now().add(const Duration(days: 3)).toUtc().toIso8601String(), 'p': 'Cafe Luna'},
    );
    final poll = ChatMessage(
      id: 'p',
      fromMe: true,
      kind: MsgKind.card,
      createdAt: DateTime(2026, 1, 1, 21, 6),
      card: {'k': 'poll', 'q': 'Where shall we eat?', 'o': ['Pizza', 'Sushi', 'Tacos']},
      answers: {'me': '1', 'them': '1'},
    );
    final once = ChatMessage(id: 'v', fromMe: false, kind: MsgKind.image, createdAt: DateTime(2026, 1, 1, 21, 7), viewOnce: true, mediaKey: 'k');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MessageBubble(message: _m('Are you free on Friday?')),
      MessageBubble(message: _m('Yes! Where to?', mine: true, read: DateTime(2026), reactions: {'them': '❤️'})),
      MessageBubble(message: _m('Passed on from a friend', forwarded: true, edited: true)),
      MessageBubble(message: invite, onAnswer: (_, _) {}),
      MessageBubble(message: poll, onAnswer: (_, _) {}),
      MessageBubble(message: once, onOpenMedia: (_) {}),
    ]);
  }
}

class _States extends StatelessWidget {
  const _States();

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SkeletonRow(),
      const SkeletonRow(),
      const SizedBox(height: Space.x4),
      const SizedBox(width: 220, child: SkeletonCard()),
      const SizedBox(height: Space.x6),
      const SizedBox(height: 240, child: EmptyState(title: 'No likes yet', message: 'When someone likes you, they appear here.', icon: Icons.favorite_border)),
      SizedBox(height: 240, child: ErrorView(error: Exception('x'), onRetry: () {})),
    ]);
  }
}
