import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/avatar.dart';

/// A person as a photo tile (4:5), for the two- and three-column views of
/// Nearby. The photo fills the tile; a dark scrim sits only behind the text.
///
/// It shows exactly what the server sent and nothing more. An anonymous member
/// has no photo and no name to show, so the tile is the light of their mode with
/// the veil, and says "Anonymous"; it never asks for a photo. Tapping opens the
/// profile through [onTap].
class ProfileTile extends ConsumerWidget {
  const ProfileTile({
    super.key,
    required this.profile,
    this.dense = false,
    this.onTap,
  });

  final PublicProfile profile;

  /// The three-column view: smaller type, no mode pill.
  final bool dense;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final p = profile;
    final light = ModeLight.of(
      p.anonymous && p.mode == 'open' ? 'incognito' : p.mode,
    );
    final showMode = p.anonymous || p.mode != 'open';
    final path = p.photos.isEmpty ? null : p.photos.first;
    final photo = path == null
        ? null
        : ref
              .watch(photoBytesProvider(path))
              .maybeWhen(
                data: (b) => Image.memory(
                  b,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  gaplessPlayback: true,
                ),
                orElse: () => null,
              );
    final onPhoto = photo != null;
    final ink = onPhoto ? Colors.white : light.ink;
    final radius = BorderRadius.circular(dense ? Radii.control : Radii.card);
    final pad = dense ? 8.0 : 12.0;
    final spoken = [
      p.title,
      if (p.idVerified) 'verified',
      if (showMode) light.label,
      if (p.distance.isNotEmpty) p.distance,
      if (p.activeText.isNotEmpty) p.activeText,
    ].join(', ');

    return Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: t.colorScheme.surfaceContainerHigh,
          child: InkWell(
            onTap: onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (photo != null)
                  photo
                else
                  DecoratedBox(
                    decoration: BoxDecoration(gradient: light.gradient),
                  ),
                if (!onPhoto)
                  Align(
                    alignment: const Alignment(0, -0.35),
                    child: Avatar(
                      name: p.displayName,
                      anonymous: p.anonymous,
                      radius: dense ? 20 : 30,
                      mode: p.mode,
                    ),
                  ),
                if (onPhoto)
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment(0, 0.15),
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0xB3000000)],
                        ),
                      ),
                    ),
                  ),
                if (showMode && !dense)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.32),
                        borderRadius: BorderRadius.circular(Radii.pill),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        child: Text(
                          light.label,
                          style: t.textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: pad,
                  right: pad,
                  bottom: pad,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              p.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  (dense
                                          ? t.textTheme.labelLarge
                                          : t.textTheme.titleSmall)
                                      ?.copyWith(
                                        color: ink,
                                        fontWeight: FontWeight.w700,
                                      ),
                            ),
                          ),
                          if (p.idVerified) ...[
                            const SizedBox(width: 4),
                            Icon(
                              Icons.verified,
                              size: dense ? 13 : 16,
                              color: ink,
                            ),
                          ],
                        ],
                      ),
                      if (p.distance.isNotEmpty)
                        Text(
                          p.distance,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodySmall?.copyWith(
                            color: ink.withValues(alpha: 0.92),
                          ),
                        ),
                      if (p.activeText.isNotEmpty)
                        Text(
                          p.activeText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodySmall?.copyWith(
                            color: ink.withValues(alpha: 0.92),
                          ),
                        ),
                    ],
                  ),
                ),
                // The hairline, drawn over the photo so the edge stays crisp in both themes.
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(color: t.colorScheme.outlineVariant),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
