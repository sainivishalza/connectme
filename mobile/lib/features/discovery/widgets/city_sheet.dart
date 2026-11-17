import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/spacing.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/states.dart';
import '../discovery_repository.dart';

/// Picks a city to explore. Nearby then shows the people who live there, from
/// where you really are: nobody in that city sees you, and your own location
/// does not change.
Future<void> showCitySheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const CitySheet(),
    );

class CitySheet extends ConsumerWidget {
  const CitySheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final cities = ref.watch(citiesProvider);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.x2),
            child: Text('Explore a city', style: t.textTheme.headlineSmall),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.x3),
            child: Text(
              'See who lives there. Nobody in that city can see you, and your own location does not change.',
              style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          ),
          Flexible(
            child: cities.when(
              loading: () => const SkeletonList(),
              error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(citiesProvider)),
              data: (list) => ListView(
                shrinkWrap: true,
                children: [
                  for (final c in list)
                    ListTile(
                      key: Key('city_${c.key}'),
                      leading: const Icon(Icons.location_city_outlined),
                      title: Text(c.name),
                      onTap: () {
                        final n = ref.read(nearbyFilterProvider.notifier);
                        n.set(ref.read(nearbyFilterProvider).copyWith(city: c.key, cityName: c.name));
                        Navigator.pop(context);
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
