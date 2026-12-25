import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models.dart';
import '../../../core/theme/spacing.dart';
import '../../../core/theme/tokens.dart' show Radii;
import '../../../shared/widgets/app_button.dart';
import '../../profile/profile_repository.dart';
import '../discovery_repository.dart';

/// Who Nearby shows. Four groups on one scrolling page, and Apply and Reset all
/// in a footer that never scrolls away. Nothing changes until Apply; closing
/// the sheet leaves the search as it was.
class FilterSheet extends ConsumerStatefulWidget {
  const FilterSheet({super.key});
  @override
  ConsumerState<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<FilterSheet> {
  late NearbyFilter _f = ref.read(nearbyFilterProvider);

  /// What Reset all goes back to. Language and city are not edited here, so they stay.
  NearbyFilter get _defaults => NearbyFilter(language: _f.language, city: _f.city, cityName: _f.cityName);

  static const _genders = {'woman': 'Women', 'man': 'Men', 'nonbinary': 'Nonbinary', 'other': 'Other'};

  /// The server's rule for an interest; anything else it would refuse.
  static final _tag = RegExp(r'^[\p{L}\p{N}][\p{L}\p{N} \-]{0,23}$', unicode: true);
  static const _maxTags = 10;

  final _tagInput = TextEditingController();

  @override
  void dispose() {
    _tagInput.dispose();
    super.dispose();
  }

  void _addTag(String raw) {
    final tag = raw.trim().toLowerCase();
    if (!_tag.hasMatch(tag)) return;
    _tagInput.clear();
    if (_f.tags.contains(tag) || _f.tags.length >= _maxTags) return;
    _set(_f.copyWith(tags: [..._f.tags, tag]));
  }

  void _toggleTag(String tag, bool on) {
    if (on) {
      _addTag(tag);
    } else {
      _set(_f.copyWith(tags: [..._f.tags]..remove(tag)));
    }
  }

  bool get _isDefault {
    final d = _defaults;
    return _f.radiusKm == d.radiusKm &&
        _f.ageMin == d.ageMin &&
        _f.ageMax == d.ageMax &&
        _f.gender == null &&
        _f.tags.isEmpty &&
        _f.goal == null &&
        _f.kids == null &&
        _f.drinking == null &&
        _f.smoking == null &&
        _f.exercise == null &&
        !_f.verifiedOnly;
  }

  void _set(NearbyFilter f) => setState(() => _f = f);

  /// How many of the choices on this sheet are on. Interests count as one.
  int get _on => [_f.gender, _f.goal, _f.kids, _f.drinking, _f.smoking, _f.exercise].where((v) => v != null).length + (_f.verifiedOnly ? 1 : 0) + (_f.tags.isEmpty ? 0 : 1);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final count = _on;
    // My own interests to tap, followed by any already chosen that are not mine.
    final interests = {...?ref.watch(meProvider).value?.tags, ..._f.tags};
    final bigText = MediaQuery.textScalerOf(context).scale(1) >= 1.4;
    final reset = TextButton(
      key: const Key('reset_filters'),
      style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
      onPressed: _isDefault ? null : () => _set(_defaults),
      child: const Text('Reset all'),
    );
    final apply = AppButton(
      key: const Key('apply_filters'),
      label: 'Apply',
      onPressed: () {
        ref.read(nearbyFilterProvider.notifier).set(_f);
        Navigator.pop(context);
      },
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.x2),
            // A wrap, so at a large text size the count drops under the title.
            child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: Space.x3, children: [
              Text('Filters', style: t.textTheme.headlineSmall),
              Text(
                count == 0 ? 'No filters on' : (count == 1 ? '1 filter on' : '$count filters on'),
                key: const Key('filters_summary'),
                style: t.textTheme.labelLarge?.copyWith(color: count == 0 ? t.colorScheme.onSurfaceVariant : t.colorScheme.secondary),
              ),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(Space.screen, Space.x2, Space.screen, Space.x4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _Group(
                  title: 'Distance',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    // Each chip already has a 48 px tap area, so rows need no extra gap.
        Wrap(spacing: 8, runSpacing: 0, children: [
                      for (final r in NearbyFilter.radii)
                        ChoiceChip(
                          key: Key('radius_$r'),
                          label: Text('$r km'),
                          selected: _f.radiusKm == r,
                          onSelected: (_) => _set(_f.copyWith(radiusKm: r)),
                        ),
                    ]),
                    const SizedBox(height: Space.x3),
                    Text('Distances are shown in rough steps, never exact.', style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ]),
                ),
                _Group(
                  title: 'Age',
                  trailing: Text('${_f.ageMin}–${_f.ageMax}', key: const Key('age_range'), style: t.textTheme.titleSmall),
                  child: RangeSlider(
                    values: RangeValues(_f.ageMin.toDouble(), _f.ageMax.toDouble()),
                    min: 18,
                    max: 80,
                    divisions: 62,
                    labels: RangeLabels('${_f.ageMin}', '${_f.ageMax}'),
                    onChanged: (v) => _set(_f.copyWith(ageMin: v.start.round(), ageMax: v.end.round())),
                  ),
                ),
                _Group(
                  title: 'Show me',
                  child: _Options(
                    label: 'Gender',
                    keyPrefix: 'f_gender',
                    options: _genders,
                    value: _f.gender,
                    onChanged: (v) => _set(v.isEmpty ? _f.copyWith(clearGender: true) : _f.copyWith(gender: v)),
                    last: true,
                  ),
                ),
                _Group(
                  title: 'Interests',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Shows people who share any of these.', style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                    if (interests.isNotEmpty) ...[
                      const SizedBox(height: Space.x2),
                      Wrap(spacing: 8, runSpacing: 0, children: [
                        for (final tag in interests)
                          FilterChip(key: Key('f_tag_$tag'), label: Text(tag), selected: _f.tags.contains(tag), onSelected: (on) => _toggleTag(tag, on)),
                      ]),
                    ],
                    TextField(
                      key: const Key('f_tag_input'),
                      controller: _tagInput,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(labelText: 'Add an interest'),
                      onSubmitted: _addTag,
                    ),
                  ]),
                ),
                _Group(
                  title: 'What they want',
                  trailing: Semantics(
                    label: 'Clear what they want',
                    excludeSemantics: true,
                    button: true,
                    child: TextButton(
                      key: const Key('clear_filters'),
                      style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                      onPressed: () => _set(NearbyFilter(radiusKm: _f.radiusKm, ageMin: _f.ageMin, ageMax: _f.ageMax, tags: _f.tags, gender: _f.gender)),
                      child: const Text('Clear'),
                    ),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _Options(label: 'Goal', keyPrefix: 'f_goal', options: DetailLabels.goal, value: _f.goal, onChanged: (v) => _set(_f.copyWith(goal: v))),
                    _Options(label: 'Kids', keyPrefix: 'f_kids', options: DetailLabels.kids, value: _f.kids, onChanged: (v) => _set(_f.copyWith(kids: v))),
                    _Options(label: 'Smoking', keyPrefix: 'f_smoking', options: DetailLabels.frequency, value: _f.smoking, onChanged: (v) => _set(_f.copyWith(smoking: v))),
                    _Options(label: 'Drinking', keyPrefix: 'f_drinking', options: DetailLabels.frequency, value: _f.drinking, onChanged: (v) => _set(_f.copyWith(drinking: v))),
                    _Options(label: 'Exercise', keyPrefix: 'f_exercise', options: DetailLabels.exercise, value: _f.exercise, onChanged: (v) => _set(_f.copyWith(exercise: v)), last: true),
                  ]),
                ),
                _Group(
                  title: 'Verification',
                  child: SwitchListTile(
                    key: const Key('f_verified'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('ID verified only'),
                    subtitle: const Text('People a moderator has checked.'),
                    value: _f.verifiedOnly,
                    onChanged: (v) => _set(_f.copyWith(verifiedOnly: v)),
                  ),
                ),
              ]),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(border: Border(top: BorderSide(color: t.colorScheme.outlineVariant))),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.screen, Space.x3, Space.screen, Space.x3),
                // Side by side, or stacked when the text is large enough that they would not fit.
                child: Flex(
                  direction: bigText ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: bigText ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
                  children: [
                    if (bigText) apply else Expanded(child: apply),
                    SizedBox(width: Space.x3, height: Space.x2),
                    reset,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A titled group: the title (and an optional action or value) above a flat,
/// hairline-edged panel.
class _Group extends StatelessWidget {
  const _Group({required this.title, required this.child, this.trailing});
  final String title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: Space.x2),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Row(children: [
              Expanded(child: Text(title, style: t.textTheme.titleMedium)),
              ?trailing,
            ]),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.card),
            border: Border.all(color: t.colorScheme.outlineVariant),
          ),
          child: Padding(padding: const EdgeInsets.all(Space.x4), child: SizedBox(width: double.infinity, child: child)),
        ),
      ]),
    );
  }
}

/// One optional filter: tap a choice to turn it on, tap it again to turn it off.
class _Options extends StatelessWidget {
  const _Options({required this.label, required this.keyPrefix, required this.options, required this.value, required this.onChanged, this.last = false});
  final String label;
  final String keyPrefix;
  final Map<String, String> options;
  final String? value;
  final ValueChanged<String> onChanged;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : Space.x4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        // Each chip already has a 48 px tap area, so rows need no extra gap.
        Wrap(spacing: 8, runSpacing: 0, children: [
          for (final e in options.entries)
            ChoiceChip(
              key: Key('${keyPrefix}_${e.key}'),
              label: Text(e.value),
              selected: value == e.key,
              onSelected: (on) => onChanged(on ? e.key : ''),
            ),
        ]),
      ]),
    );
  }
}
