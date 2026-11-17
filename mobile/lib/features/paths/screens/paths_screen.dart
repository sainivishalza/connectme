import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/states.dart';
import '../../discovery/widgets/profile_actions.dart';
import '../../discovery/widgets/profile_sheet.dart';
import '../paths_repository.dart';

/// People who were near you, at about the same time, in the last 48 hours. It works
/// both ways and says plainly what it keeps: only while the app is open, never in the
/// background, a place about a kilometre wide and a two-hour window, deleted after 48
/// hours. It is off until you turn it on.
class PathsScreen extends ConsumerStatefulWidget {
  const PathsScreen({super.key});

  @override
  ConsumerState<PathsScreen> createState() => _PathsScreenState();
}

class _PathsScreenState extends ConsumerState<PathsScreen> {
  bool _busy = false;

  Future<void> _set(bool on) async {
    setState(() => _busy = true);
    try {
      await ref.read(pathsRepositoryProvider).setEnabled(on);
      ref.invalidate(pathsProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(pathsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Crossed paths')),
      body: v.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(pathsProvider)),
        data: (view) {
          if (!view.enabled) return _TurnOn(busy: _busy, onTurnOn: () => _set(true));
          return RefreshIndicator(
            onRefresh: () async => ref.refresh(pathsProvider.future),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile(
                    key: const Key('paths_switch'),
                    secondary: const Icon(Icons.route_outlined),
                    title: const Text('Crossed paths is on'),
                    subtitle: const Text('Turn it off and everything kept about you is deleted at once.'),
                    value: true,
                    onChanged: _busy ? null : (on) => _set(on),
                  ),
                ),
                const SizedBox(height: 8),
                if (view.crossings.isEmpty)
                  const SizedBox(
                    height: 320,
                    child: EmptyState(
                      title: 'No crossed paths yet',
                      message: 'When someone who turned this on was near you, they show up here for 48 hours.',
                      icon: Icons.route_outlined,
                    ),
                  )
                else
                  for (final x in view.crossings)
                    Card(
                      child: ListTile(
                        key: Key('crossing_${x.profile.ref}'),
                        leading: CircleAvatar(child: Text(x.profile.title.characters.first.toUpperCase())),
                        title: Text(x.profile.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: x.whenText.isEmpty ? null : Text(x.whenText),
                        onTap: () => showProfileSheet(
                          context,
                          x.profile,
                          onDecide: (sheet, action) async {
                            final done = await swipeFromProfile(context, sheet, ref, x.profile, action);
                            ref.invalidate(pathsProvider);
                            return done;
                          },
                        ),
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
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.route_outlined, size: 40, color: t.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text('See who was near you', style: t.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'Crossed paths shows people who were near you, at about the same time, in the last 48 hours. '
              'It only notices while the app is open: nothing is recorded in the background. '
              'What is kept is a place about a kilometre wide and a two-hour window, never your exact position, '
              'and it is deleted after 48 hours. It works both ways: you only see people who turned it on too, '
              'and only members who are in Open mode. You can turn it off at any time, and that deletes what is kept.',
              key: const Key('paths_explanation'),
              style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            AppButton(key: const Key('turn_on_paths'), label: 'Turn on crossed paths', busy: busy, onPressed: busy ? null : onTurnOn),
          ],
        ),
      ),
    );
  }
}
