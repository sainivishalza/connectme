import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/connection.dart';
import '../../core/theme/spacing.dart';

/// Puts a quiet notice above the whole app while the server cannot be reached.
/// It takes the status-bar space itself, so the screen below keeps its layout.
class OfflineFrame extends ConsumerWidget {
  const OfflineFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(connectionProvider);
    return Column(children: [
      AnimatedSize(
        duration: MediaQuery.of(context).disableAnimations ? Duration.zero : Motion.base,
        curve: Motion.curve,
        alignment: Alignment.topCenter,
        child: online ? const SizedBox(width: double.infinity) : _Notice(onRetry: () => ref.read(connectionProvider.notifier).retry()),
      ),
      // The notice already covers the status bar, so the screen must not pad for it twice.
      Expanded(child: online ? child : MediaQuery.removePadding(context: context, removeTop: true, child: child)),
    ]);
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Material(
        key: const Key('offline_banner'),
        color: cs.surfaceContainerHigh,
        child: DecoratedBox(
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant))),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.screen, Space.x1, Space.x2, Space.x1),
              // A wrap, so at a large text size the button drops below the words
              // instead of squeezing them into a column.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.cloud_off_outlined, size: 18, color: cs.onSurfaceVariant),
                    const SizedBox(width: Space.x3),
                    Flexible(child: Text("No connection. We'll keep trying.", style: t.textTheme.bodyMedium)),
                  ]),
                  TextButton(key: const Key('offline_retry'), onPressed: onRetry, child: const Text('Try now')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
