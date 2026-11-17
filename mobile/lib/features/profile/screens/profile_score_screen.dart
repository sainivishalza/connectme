import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models.dart';
import '../../../core/theme/spacing.dart';
import '../../../core/theme/tokens.dart' show Radii;
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/states.dart';
import '../profile_repository.dart';
import '../widgets/completeness_card.dart' show stepRoute;
import '../widgets/score_ring.dart';

/// A few words for the score, so the number is never alone.
String scoreCaption(int percent) {
  if (percent >= 100) return 'Your profile is complete';
  if (percent >= 90) return 'Almost complete';
  if (percent >= 60) return 'Nearly there';
  if (percent >= 30) return 'Taking shape';
  return 'A good place to start';
}

/// The profile score in full: a ring, the one step worth doing next, and every
/// step with what it is worth. The suggestion can be put off ("Not now") and
/// the next one shows; that is only for this visit, and a skipped step stays in
/// the checklist.
class ProfileScoreScreen extends ConsumerStatefulWidget {
  const ProfileScoreScreen({super.key});

  @override
  ConsumerState<ProfileScoreScreen> createState() => _ProfileScoreScreenState();
}

class _ProfileScoreScreenState extends ConsumerState<ProfileScoreScreen> {
  final _skipped = <String>{};

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile score')),
      body: me.when(
        loading: () => const Padding(padding: EdgeInsets.all(Space.screen), child: SkeletonCard()),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(meProvider)),
        data: (p) => RefreshIndicator(
          onRefresh: () async => ref.refresh(meProvider.future),
          child: _Body(completeness: p.completeness, skipped: _skipped, onSkip: (k) => setState(() => _skipped.add(k))),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.completeness, required this.skipped, required this.onSkip});
  final Completeness completeness;
  final Set<String> skipped;
  final void Function(String key) onSkip;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = completeness;
    final points = {for (final s in c.steps) s.key: s.points};
    // Without a checklist from the server (an older one), show the pending steps only.
    final steps = c.steps.isNotEmpty ? c.steps : [for (final k in c.nextSteps) CompletenessStep(key: k, points: 0, done: false)];
    final pending = [for (final k in c.nextSteps) k];
    final next = pending.where((k) => !skipped.contains(k)).firstOrNull;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(Space.screen, Space.x4, Space.screen, Space.x10),
      children: [
        Center(
          child: Semantics(
            label: 'Profile score ${c.percent} out of 100',
            excludeSemantics: true,
            child: ScoreRing(
              percent: c.percent,
              child: Text('${c.percent}', key: const Key('score_number'), style: t.textTheme.displayMedium),
            ),
          ),
        ),
        const SizedBox(height: Space.x4),
        Text(scoreCaption(c.percent), textAlign: TextAlign.center, style: t.textTheme.titleLarge),
        const SizedBox(height: Space.x6),
        if (next != null)
          _NextStep(
            key: const Key('score_next'),
            stepKey: next,
            points: points[next] ?? 0,
            onSkip: () => onSkip(next),
          )
        else if (pending.isNotEmpty)
          Padding(
            key: const Key('score_skipped_all'),
            padding: const EdgeInsets.only(bottom: Space.x2),
            child: Text('You can come back to any step below.', textAlign: TextAlign.center, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ),
        const SizedBox(height: Space.x4),
        Card(
          child: Column(children: [
            for (var i = 0; i < steps.length; i++) ...[
              if (i > 0) Divider(height: 1, color: t.colorScheme.outlineVariant),
              _StepRow(step: steps[i]),
            ],
          ]),
        ),
      ],
    );
  }
}

/// The suggestion: outlined in the accent, with what it is worth.
class _NextStep extends StatelessWidget {
  const _NextStep({super.key, required this.stepKey, required this.points, required this.onSkip});
  final String stepKey;
  final int points;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card), side: BorderSide(color: t.colorScheme.secondary, width: 1.6)),
      child: Padding(
        padding: const EdgeInsets.all(Space.x5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(Completeness.stepText(stepKey), style: t.textTheme.titleMedium)),
            if (points > 0) ...[const SizedBox(width: Space.x3), _PointsPill(points)],
          ]),
          const SizedBox(height: Space.x2),
          Text(Completeness.stepWhy(stepKey), style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: Space.x4),
          Wrap(spacing: Space.x3, runSpacing: Space.x2, children: [
            FilledButton(
              onPressed: () => context.push(stepRoute(stepKey)),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              child: Text(Completeness.stepAction(stepKey)),
            ),
            TextButton(onPressed: onSkip, style: TextButton.styleFrom(minimumSize: const Size(0, 48)), child: const Text('Not now')),
          ]),
        ]),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step});
  final CompletenessStep step;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final done = step.done;
    return ListTile(
      key: Key('score_step_${step.key}'),
      minVerticalPadding: Space.x3,
      leading: Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, color: done ? t.colorScheme.secondary : t.colorScheme.outline),
      title: Text(
        Completeness.stepText(step.key),
        style: t.textTheme.bodyLarge?.copyWith(
          decoration: done ? TextDecoration.lineThrough : null,
          color: done ? t.colorScheme.onSurfaceVariant : t.colorScheme.onSurface,
        ),
      ),
      trailing: !done && step.points > 0 ? _PointsPill(step.points) : null,
      onTap: done ? null : () => context.push(stepRoute(step.key)),
    );
  }
}

class _PointsPill extends StatelessWidget {
  const _PointsPill(this.points);
  final int points;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: t.colorScheme.secondaryContainer, borderRadius: BorderRadius.circular(Radii.pill)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text('+$points', style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSecondaryContainer, fontWeight: FontWeight.w700)),
      ),
    );
  }
}
