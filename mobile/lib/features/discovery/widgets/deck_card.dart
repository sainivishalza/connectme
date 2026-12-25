import '../../profile/widgets/status.dart';
import '../../profile/widgets/detail_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models.dart';
import '../../../core/theme/tokens.dart';
import 'photo_carousel.dart';

/// One person in the swipe deck: the photo fills the card and the name, a few
/// facts and a line about them sit at the bottom (on a dark fade over a photo). Tap the
/// middle to open the whole profile; the edges flip through photos.
/// What a screen reader says for a card: who, how old, how well they match,
/// and the facts. An anonymous person is just "Anonymous".
String describeProfile(PublicProfile p) => [
      p.age == null ? p.title : '${p.title}, ${p.age}',
      if (p.idVerified) 'ID verified',
      if (p.quizMatch > 0) '${p.quizMatch}% quiz match',
      if (p.charmLevel >= 2) 'Charm level ${p.charmLevel}',
      if (p.distance.isNotEmpty) p.distance,
      if (p.activeText.isNotEmpty) p.activeText,
      if (p.mood.isNotEmpty) 'Status: ${p.mood}',
      if (p.intro.isNotEmpty) p.intro,
    ].join('. ');

class DeckCard extends StatelessWidget {
  const DeckCard({super.key, required this.profile, this.like = 0, this.nope = 0, this.superLike = 0, this.onOpen, this.peeking = false});

  final PublicProfile profile;

  /// 0..1 strength of the drag towards each action; fades the stamps in.
  final double like;
  final double nope;
  final double superLike;
  final VoidCallback? onOpen;

  /// Waiting under the top card: only its lower edge shows.
  final bool peeking;

  @override
  Widget build(BuildContext context) {
    final p = profile;
    final t = Theme.of(context);
    final light = ModeLight.of(p.anonymous && p.mode == 'open' ? 'incognito' : p.mode);
    // White on a dark fade over a photo; the theme's own ink on the veil.
    final onPhoto = p.photos.isNotEmpty;
    final ink = onPhoto ? Colors.white : t.colorScheme.onSurface;
    final facts = <String>[
      if (p.distance.isNotEmpty) p.distance,
      if (p.activeText.isNotEmpty) p.activeText,
      if (p.hotelName.isNotEmpty) p.hotelName,
      if (p.details?.goal.isNotEmpty ?? false) DetailLabels.goal[p.details!.goal] ?? '',
    ].where((s) => s.isNotEmpty).toList();
    final line = p.intro.isNotEmpty ? p.intro : (p.prompts.isNotEmpty ? p.prompts.first.answer : '');
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.hero),
      child: DecoratedBox(
        decoration: BoxDecoration(color: t.colorScheme.surfaceContainerHighest),
        child: PhotoCarousel(
          profile: p,
          onCenterTap: onOpen,
          hiddenNote: false, // the card says it under the name
          child: Stack(fit: StackFit.expand, children: [
            // A long, soft fade so text is legible over any photo, light or dark.
            if (onPhoto && !peeking)
            const IgnorePointer(
              key: Key('deck_scrim'),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.42, 0.68, 1.0],
                    colors: [Color(0x00000000), Color(0x00000000), Color(0x59000000), Color(0xE6000000)],
                  ),
                ),
              ),
            ),
            // A hairline in the person's own light: it says which mode they are in.
            IgnorePointer(
              child: DecoratedBox(
                key: const Key('deck_edge'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.hero),
                  border: Border.all(color: light.solid, width: 1.5),
                ),
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: 18,
              child: IgnorePointer(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: p.title),
                          if (p.age != null)
                            TextSpan(text: ', ${p.age}', style: t.textTheme.headlineSmall?.copyWith(fontFamily: Fonts.ui, color: ink.withValues(alpha: 0.86))),
                        ]),
                        key: const Key('deck_name'),
                        style: t.textTheme.displaySmall?.copyWith(color: ink, shadows: onPhoto ? const [Shadow(color: Color(0x66000000), blurRadius: 12)] : null),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (p.idVerified) ...[const SizedBox(width: 8), Icon(Icons.verified, color: ink, size: 24, key: const Key('verified_badge'))],
                    if (p.charmLevel >= 2) ...[const SizedBox(width: 8), CharmBadge(level: p.charmLevel, onDark: onPhoto)],
                    if (p.vip) ...[const SizedBox(width: 6), Icon(Icons.workspace_premium, color: t.colorScheme.tertiary, size: 24)],
                  ]),
                  if (p.mood.isNotEmpty) ...[const SizedBox(height: 8), Align(alignment: Alignment.centerLeft, child: StatusPill(text: p.mood, onDark: onPhoto))],
                  if (p.quizMatch > 0) ...[const SizedBox(height: 8), QuizMatchBadge(percent: p.quizMatch, onDark: onPhoto)],
                  if (facts.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      for (final f in facts)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: onPhoto ? Colors.black.withValues(alpha: 0.45) : t.colorScheme.surface,
                            borderRadius: BorderRadius.circular(Radii.pill),
                          ),
                          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: Text(f, style: t.textTheme.labelMedium?.copyWith(color: ink))),
                        ),
                    ]),
                  ],
                  if (line.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyLarge?.copyWith(color: ink)),
                  ],
                  if (p.anonymous) ...[
                    const SizedBox(height: 8),
                    Row(children: [
                      Icon(Icons.lock_outline, size: 16, color: ink),
                      const SizedBox(width: 6),
                      Flexible(child: Text('Anonymous until you both reveal', style: t.textTheme.labelMedium?.copyWith(color: ink))),
                    ]),
                  ],
                ]),
              ),
            ),
            Positioned(top: 32, left: 20, child: _Stamp(key: const Key('stamp_like'), text: 'Like', color: ink, amount: like, angle: -0.35)),
            Positioned(top: 32, right: 20, child: _Stamp(key: const Key('stamp_nope'), text: 'Pass', color: ink, amount: nope, angle: 0.35)),
            Positioned(
              left: 0,
              right: 0,
              top: 128,
              child: Center(child: _Stamp(key: const Key('stamp_super'), text: 'Super like', color: ink, amount: superLike, angle: 0)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Stamp extends StatelessWidget {
  const _Stamp({super.key, required this.text, required this.color, required this.amount, required this.angle});
  final String text;
  final Color color;
  final double amount;
  final double angle;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Opacity(
        opacity: amount.clamp(0, 1),
        child: Transform.rotate(
          angle: angle,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(border: Border.all(color: color, width: 2), borderRadius: BorderRadius.circular(Radii.control)),
            child: Text(text, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontFamily: Fonts.ui, color: color, fontWeight: FontWeight.w600)),
          ),
        ),
      ),
    );
  }
}
