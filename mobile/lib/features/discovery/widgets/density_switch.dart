import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/settings/display_settings.dart';

/// Chooses how many people Nearby shows per row. The choice is kept on this
/// device (see [DisplayPrefs.browseColumns]).
class DensitySwitch extends ConsumerWidget {
  const DensitySwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(
      displayPrefsProvider.select((p) => p.browseColumns),
    );
    return SegmentedButton<int>(
      showSelectedIcon: false,
      style: const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(48, 44)),
        visualDensity: VisualDensity.compact,
      ),
      segments: const [
        ButtonSegment(
          value: 1,
          icon: Icon(Icons.view_agenda_outlined),
          tooltip: 'One column',
        ),
        ButtonSegment(
          value: 2,
          icon: Icon(Icons.grid_view_outlined),
          tooltip: 'Two columns',
        ),
        ButtonSegment(
          value: 3,
          icon: Icon(Icons.apps),
          tooltip: 'Three columns',
        ),
      ],
      selected: {
        const [1, 2, 3].contains(chosen) ? chosen : 2,
      },
      onSelectionChanged: (s) {
        final prefs = ref.read(displayPrefsProvider);
        ref
            .read(displayPrefsProvider.notifier)
            .set(prefs.copyWith(browseColumns: s.first));
      },
    );
  }
}
