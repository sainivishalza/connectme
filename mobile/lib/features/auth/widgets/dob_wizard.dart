import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/spacing.dart';
import '../../../core/validators.dart';

/// Days in a month, counting leap years (1900 was not one, 2000 was).
int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// Birth years that can be chosen, newest first: from the year of the newest
/// person who is 18 back 100 years. "18" is decided by [Validators.isAdult], the
/// same rule (the UTC-12 calendar) the server applies, so the app never offers a
/// date the server would refuse.
List<int> adultYears(DateTime now) {
  final ref = now.toUtc().subtract(const Duration(hours: 12));
  return [for (var y = ref.year - 18; y >= now.year - 100; y--) y];
}

/// A day is offered only when it makes the person 18 or older.
bool dayEnabled(int year, int month, int day, DateTime now) => Validators.isAdult(DateTime(year, month, day), now);

/// A month is offered when at least its first day is allowed.
bool monthEnabled(int year, int month, DateTime now) => dayEnabled(year, month, 1, now);

/// Asks for a date of birth one part at a time: year, then month, then day.
/// Returns the date, or null when the sheet is closed without one.
Future<DateTime?> showDobWizard(BuildContext context, {DateTime? now}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (c) => DobWizard(now: now ?? DateTime.now()),
  );
}

enum _Step { year, month, day }

class DobWizard extends StatefulWidget {
  const DobWizard({super.key, required this.now});
  final DateTime now;

  @override
  State<DobWizard> createState() => _DobWizardState();
}

class _DobWizardState extends State<DobWizard> {
  int? _year;
  int? _month;

  _Step get _step => _year == null ? _Step.year : (_month == null ? _Step.month : _Step.day);

  void _back() {
    switch (_step) {
      case _Step.year:
        Navigator.pop(context);
      case _Step.month:
        setState(() => _year = null);
      case _Step.day:
        setState(() => _month = null);
    }
  }

  String _monthName(int m) => DateFormat.MMM(Localizations.localeOf(context).toLanguageTag()).format(DateTime(2000, m));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final subtitle = switch (_step) {
      _Step.year => 'What year were you born?',
      _Step.month => 'What month were you born?',
      _Step.day => 'What day were you born?',
    };
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.92,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.screen, 0, Space.screen, Space.x4),
        // One scroll for everything, so at a large text size the header scrolls away
        // and the choices get the whole sheet.
        child: LayoutBuilder(builder: (context, box) {
          final cols = (box.maxWidth / (64 * scale.clamp(1.0, 2.4))).floor().clamp(2, 6);
          return CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  IconButton.outlined(
                    key: const Key('dob_back'),
                    tooltip: 'Back',
                    onPressed: _back,
                    icon: const Icon(Icons.arrow_back),
                    style: IconButton.styleFrom(minimumSize: const Size.square(48)),
                  ),
                  const SizedBox(width: Space.x3),
                  Expanded(child: Text('Your date of birth', style: t.textTheme.headlineSmall)),
                ]),
                const SizedBox(height: Space.x3),
                Wrap(spacing: Space.x2, children: [
                  if (_year != null)
                    ActionChip(
                      key: const Key('dob_chip_year'),
                      avatar: const Icon(Icons.undo, size: 16),
                      label: Text('Year: $_year'),
                      onPressed: () => setState(() {
                        _year = null;
                        _month = null;
                      }),
                    ),
                  if (_month != null)
                    ActionChip(
                      key: const Key('dob_chip_month'),
                      avatar: const Icon(Icons.undo, size: 16),
                      label: Text('Month: ${_monthName(_month!)}'),
                      onPressed: () => setState(() => _month = null),
                    ),
                ]),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.x2),
                  child: Text(subtitle, style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ),
              ]),
            ),
            SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: Space.x2,
                crossAxisSpacing: Space.x2,
                mainAxisExtent: (22 * scale + 16).clamp(52.0, 90.0),
              ),
              delegate: SliverChildListDelegate(switch (_step) {
                _Step.year => [for (final y in adultYears(widget.now)) _Option(key: Key('dob_year_$y'), label: '$y', onTap: () => setState(() => _year = y))],
                _Step.month => [
                    for (var m = 1; m <= 12; m++)
                      _Option(
                        key: Key('dob_month_$m'),
                        label: _monthName(m),
                        onTap: monthEnabled(_year!, m, widget.now) ? () => setState(() => _month = m) : null,
                      ),
                  ],
                _Step.day => [
                    for (var d = 1; d <= daysInMonth(_year!, _month!); d++)
                      _Option(
                        key: Key('dob_day_$d'),
                        label: '$d',
                        onTap: dayEnabled(_year!, _month!, d, widget.now) ? () => Navigator.pop(context, DateTime(_year!, _month!, d)) : null,
                      ),
                  ],
              }),
            ),
          ]);
        }),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonal(
      onPressed: onTap,
      style: FilledButton.styleFrom(minimumSize: const Size(0, 52), padding: EdgeInsets.zero),
      child: Text(label, maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
    );
  }
}
