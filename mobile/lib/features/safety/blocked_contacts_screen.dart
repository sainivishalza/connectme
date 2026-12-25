import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/spacing.dart';
import '../../shared/widgets/app_snack.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/states.dart';
import 'safety_repository.dart';

/// People the member never wants to meet, named by email or phone number,
/// whether or not they are on ConnectMe. Only a masked hint comes back.
class BlockedContactsScreen extends ConsumerStatefulWidget {
  const BlockedContactsScreen({super.key});

  @override
  ConsumerState<BlockedContactsScreen> createState() => _BlockedContactsScreenState();
}

class _BlockedContactsScreenState extends ConsumerState<BlockedContactsScreen> {
  final _input = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    final ok = await guarded(context, () => ref.read(safetyRepositoryProvider).blockContact(text));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _input.clear();
      ref.invalidate(blockedContactsProvider);
    }
  }

  Future<void> _remove(String id) async {
    final ok = await guarded(context, () => ref.read(safetyRepositoryProvider).unblockContact(id));
    if (ok && mounted) ref.invalidate(blockedContactsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final list = ref.watch(blockedContactsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked contacts')),
      body: ListView(padding: const EdgeInsets.all(Space.screen), children: [
        Text(
          'Add an email address or a phone number. You and whoever has it will never see each other, '
          'even if they join later. They are not told.',
          style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: Space.x4),
        TextField(
          key: const Key('contact_input'),
          controller: _input,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Email or phone with country code'),
          onSubmitted: (_) => _add(),
        ),
        const SizedBox(height: Space.x3),
        FilledButton(key: const Key('contact_add'), onPressed: _busy ? null : _add, child: const Text('Block')),
        const SizedBox(height: Space.x6),
        ...list.when(
          loading: () => [const SkeletonRow()],
          error: (e, _) => [ErrorView(error: e, onRetry: () => ref.invalidate(blockedContactsProvider))],
          data: (entries) => entries.isEmpty
              ? [Text('No contacts blocked yet', style: t.textTheme.bodyMedium)]
              : [
                  for (final c in entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(c.hint),
                      trailing: IconButton(
                        key: Key('contact_remove_${c.id}'),
                        tooltip: 'Unblock',
                        icon: const Icon(Icons.close),
                        onPressed: () => _remove(c.id),
                      ),
                    ),
                ],
        ),
      ]),
    );
  }
}
