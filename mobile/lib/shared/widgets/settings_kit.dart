import 'package:material_ui/material_ui.dart';

import '../../core/theme/spacing.dart';
import '../../core/theme/tokens.dart';
import 'brand_hero.dart';

/// The page every settings screen sits on: the soft background, a bar with no
/// fill, and a list with the app's side margin. Put [SettingsGroup]s and
/// [SettingsHeading]s inside it.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.title, this.children = const [], this.intro, this.body});

  final String title;

  /// Replaces the list for a page that is loading or has failed.
  final Widget? body;

  /// A line or two under the bar that says what the page is for.
  final String? intro;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return LightWash(
      strength: 0.3,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(backgroundColor: Colors.transparent, title: Text(title)),
        body: body ??
            ListView(
          padding: const EdgeInsets.fromLTRB(Space.screen, Space.x2, Space.screen, Space.x10),
          children: [
            if (intro != null) Padding(padding: const EdgeInsets.only(bottom: Space.x2), child: Text(intro!, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant))),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A heading above a group of settings.
class SettingsHeading extends StatelessWidget {
  const SettingsHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.x1, Space.x5, Space.x1, Space.x2),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );
}

/// A small quiet line under a group: what it means, or who it applies to.
class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.x1, Space.x2, Space.x1, 0),
      child: Text(text, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
    );
  }
}

/// Rows that belong together on one card with a hairline between them, so a
/// page reads as a few groups rather than one long list.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children, this.indent = 16});
  final List<Widget> children;

  /// How far the hairline between rows is indented (60 clears a leading icon).
  final double indent;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.card), border: Border.all(color: cs.outlineVariant)),
      child: Material(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(Radii.card),
        clipBehavior: Clip.antiAlias,
        child: ListTileTheme(
          iconColor: cs.onSurfaceVariant,
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) settingsHairline(context, indent: indent),
              children[i],
            ],
          ]),
        ),
      ),
    );
  }
}

/// The thin line between two rows of a [SettingsGroup].
Widget settingsHairline(BuildContext context, {double indent = 16}) => Divider(height: 1, indent: indent, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5));
