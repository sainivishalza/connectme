import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/states.dart';
import '../../discovery/widgets/profile_sheet.dart';
import '../visitors_repository.dart';

/// Who opened your profile in the last two weeks. It works both ways: you see
/// visitors only if you let people see your own visits, and only visitors who
/// did the same. Anonymous members never appear, in either direction.
class VisitorsScreen extends ConsumerStatefulWidget {
  const VisitorsScreen({super.key});

  @override
  ConsumerState<VisitorsScreen> createState() => _VisitorsScreenState();
}

class _VisitorsScreenState extends ConsumerState<VisitorsScreen> {
  bool _busy = false;

  Future<void> _turnOn() async {
    setState(() => _busy = true);
    try {
      await ref.read(visitorsRepositoryProvider).setShow(true);
      ref.invalidate(visitorsProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(visitorsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Visitors')),
      body: v.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorView(
          error: e,
          onRetry: () => ref.invalidate(visitorsProvider),
        ),
        data: (view) {
          if (!view.enabled) return _TurnOn(busy: _busy, onTurnOn: _turnOn);
          if (view.visitors.isEmpty) {
            return const EmptyState(
              title: 'No visitors yet',
              message: 'People who opened your profile in the last two weeks show up here.',
              icon: Icons.visibility_outlined,
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.refresh(visitorsProvider.future),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final x in view.visitors)
                  Card(
                    child: ListTile(
                      key: Key('visitor_${x.profile.ref}'),
                      leading: CircleAvatar(
                        child: Text(
                          x.profile.title.characters.first.toUpperCase(),
                        ),
                      ),
                      title: Text(
                        x.profile.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: x.visitedText.isEmpty
                          ? null
                          : Text(x.visitedText),
                      onTap: () => showProfileSheet(context, x.profile),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TurnOn extends StatelessWidget {
  const _TurnOn({required this.busy, required this.onTurnOn});
  final bool busy;
  final VoidCallback onTurnOn;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.visibility_outlined,
              size: 40,
              color: t.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              'See who visited you',
              style: t.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'This works both ways: you see who opened your profile only if you let people see that you opened theirs. Members who are anonymous never appear, and you can turn it off at any time. Turning it off deletes the visits recorded about you.',
              style: t.textTheme.bodyMedium?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            AppButton(
              key: const Key('turn_on_visits'),
              label: 'Turn on visits',
              busy: busy,
              onPressed: busy ? null : onTurnOn,
            ),
          ],
        ),
      ),
    );
  }
}
