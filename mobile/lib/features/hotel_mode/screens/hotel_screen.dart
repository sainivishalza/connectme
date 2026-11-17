import 'package:material_ui/material_ui.dart';
import '../../../l10n/app_localizations.dart';
import '../../../core/theme/tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_snack.dart';
import '../../../shared/widgets/brand_hero.dart';
import '../../../shared/widgets/pill_tabs.dart';
import '../../../shared/widgets/reveal.dart';
import '../../../shared/widgets/states.dart';
import '../../chat/widgets/chat_sheets.dart' show pickReportReason;
import '../../discovery/discovery_repository.dart';
import '../../discovery/widgets/profile_card.dart';
import '../../profile/profile_repository.dart';
import '../hotel_repository.dart';
import '../moods.dart';

/// Hotel / same-place discovery. Not checked in: detect a venue and check in.
/// Checked in: anonymous feed, "anyone want dinner?" board and drinks.
class HotelScreen extends ConsumerWidget {
  const HotelScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stay = ref.watch(currentStayProvider);
    return stay.when(
      loading: () => const Scaffold(body: Loader()),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: Text(AppLocalizations.of(context)?.sHotelMode ?? 'Hotel mode')),
        body: ErrorView(error: e, onRetry: () => ref.invalidate(currentStayProvider)),
      ),
      data: (s) => s == null ? const _CheckInView() : _StayView(stay: s),
    );
  }
}

class _CheckInView extends ConsumerStatefulWidget {
  const _CheckInView();
  @override
  ConsumerState<_CheckInView> createState() => _CheckInViewState();
}

class _CheckInViewState extends ConsumerState<_CheckInView> {
  bool _locating = false;
  String? _busyHotel;

  Future<void> _locate() async {
    setState(() => _locating = true);
    final ok = await guarded(context, () => shareLocation(ref));
    if (mounted) setState(() => _locating = false);
    if (ok) ref.invalidate(detectedHotelsProvider);
  }

  Future<void> _checkIn(Hotel h) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Check in at ${h.name}?'),
        content: const Text(
          'You will be anonymous to other guests until you both choose to reveal. '
          'Everything from your stay (chats, matches, gifts, posts) is deleted 24 hours after you check out.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(AppLocalizations.of(context)?.sNotNow ?? 'Not now')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(AppLocalizations.of(context)?.sCheckIn ?? 'Check in')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _busyHotel = h.id);
    final ok = await guarded(context, () async {
      // The server verifies a fresh location inside the fence, so refresh it first.
      await shareLocation(ref);
      await ref.read(hotelRepositoryProvider).checkIn(h.id);
    });
    if (mounted) setState(() => _busyHotel = null);
    if (ok) {
      ref.invalidate(currentStayProvider);
      ref.invalidate(meProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hotels = ref.watch(detectedHotelsProvider);
    return LightWash(
      tone: ModeLight.lamplight,
      strength: 0.55,
      child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(AppLocalizations.of(context)?.sHotelMode ?? 'Hotel mode')),
      body: hotels.when(
        loading: () => const Loader(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(detectedHotelsProvider)),
        data: (list) => RefreshIndicator(
          onRefresh: () async => ref.refresh(detectedHotelsProvider.future),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              const Reveal(child: _HotelIntro()),
              const SizedBox(height: 24),
              if (list.isEmpty)
                Reveal(
                  index: 1,
                  child: _NoVenue(
                    onFind: _locate,
                    busy: _locating,
                  ),
                )
              else ...[
                Reveal(
                  index: 1,
                  child: Row(children: [
                    Expanded(child: Text(list.length == 1 ? 'A venue near you' : 'Venues near you', style: Theme.of(context).textTheme.titleLarge)),
                    TextButton.icon(
                      key: const Key('detect'),
                      onPressed: _locating ? null : _locate,
                      icon: const Icon(Icons.my_location, size: 18),
                      label: const Text('Search again'),
                    ),
                  ]),
                ),
                const SizedBox(height: 8),
                for (final (i, h) in list.indexed)
                  Reveal(
                    index: i + 2,
                    child: _VenueCard(
                      hotel: h,
                      busy: _busyHotel == h.id,
                      disabled: _busyHotel != null,
                      onCheckIn: () => _checkIn(h),
                    ),
                  ),
              ],
              const SizedBox(height: 28),
              const Reveal(index: 3, child: _Promises()),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _StayView extends ConsumerWidget {
  const _StayView({required this.stay});
  final CheckIn stay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = stay.hotel.id;
    return DefaultTabController(
      length: 3,
      child: LightWash(
        tone: ModeLight.lamplight,
        strength: 0.45,
        child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          // A long hotel name shrinks to the room the Check out button leaves, instead of being cut.
          title: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(stay.hotel.name, key: const Key('hotel_title'))),
          actions: [
            TextButton(
              key: const Key('checkout'),
              onPressed: () async {
                final ok = await guarded(context, () => ref.read(hotelRepositoryProvider).checkOut());
                if (ok) {
                  ref.invalidate(currentStayProvider);
                  ref.invalidate(meProvider);
                  if (context.mounted) showMessage(context, 'Checked out. Your stay data is deleted in 24 hours.');
                }
              },
              child: Text(AppLocalizations.of(context)?.sCheckOut ?? 'Check out'),
            ),
          ],
          bottom: const PillTabBar(tabs: [Tab(text: 'Guests'), Tab(text: 'Board'), Tab(text: 'Drinks')]),
        ),
        body: Column(children: [
          const _StayStatus(),
          Expanded(child: TabBarView(children: [_Guests(hotelId: id, myMood: stay.mood), _Board(hotelId: id), _Drinks(hotelId: id)])),
        ]),
      ),
      ),
    );
  }
}

class _Guests extends ConsumerWidget {
  const _Guests({required this.hotelId, required this.myMood});
  final String hotelId;
  final String myMood;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(hotelFeedProvider(hotelId));
    // The mood chips can grow tall at large text sizes: they scroll within a
    // share of the page instead of pushing the guest list off it.
    return LayoutBuilder(
      builder: (context, box) => Column(children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: box.maxHeight * 0.45),
          child: SingleChildScrollView(child: _MoodBar(myMood: myMood)),
        ),
        Expanded(child: _list(context, ref, feed)),
      ]),
    );
  }

  Widget _list(BuildContext context, WidgetRef ref, AsyncValue<List<PublicProfile>> feed) {
    return AsyncListView<PublicProfile>(
      value: feed,
      onRefresh: () async => ref.refresh(hotelFeedProvider(hotelId).future),
      emptyTitle: 'No other guests yet',
      emptyMessage: 'People who check in here will appear, anonymously.',
      emptyIcon: Icons.people_outline,
      itemBuilder: (c, p) => ProfileCard(
        profile: p,
        onPass: () async {
          await guarded(c, () => ref.read(discoveryRepositoryProvider).swipe(p.ref, 'pass'));
          ref.invalidate(hotelFeedProvider(hotelId));
        },
        onLike: () async {
          SwipeResult? r;
          await guarded(c, () async => r = await ref.read(discoveryRepositoryProvider).swipe(p.ref, 'like'));
          ref.invalidate(hotelFeedProvider(hotelId));
          if (r?.matched == true && c.mounted) showMessage(c, "It's a match! Find them under Chats.");
        },
        onTap: () => _sendDrink(c, ref, p),
      ),
    );
  }

  /// A tap on a guest sends them an anonymous drink, so it asks first: nobody
  /// should message a stranger by brushing a card.
  Future<void> _sendDrink(BuildContext c, WidgetRef ref, PublicProfile p) async {
    final yes = await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        key: const Key('drink_confirm'),
        title: const Text('Send an anonymous drink?'),
        content: const Text(
          'They will see that a guest at the hotel bought them a drink, not who. '
          'So that a drink can be reported, we keep a private note of who sent it for 30 days after your stay.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(AppLocalizations.of(c)?.sNotNow ?? 'Not now')),
          FilledButton(key: const Key('drink_send'), onPressed: () => Navigator.pop(d, true), child: const Text('Send drink')),
        ],
      ),
    );
    if (yes != true || !c.mounted) return;
    final ok = await guarded(c, () => ref.read(hotelRepositoryProvider).sendDrink(hotelId, p.ref));
    if (ok && c.mounted) showMessage(c, 'Drink sent anonymously.');
  }
}

class _Board extends ConsumerStatefulWidget {
  const _Board({required this.hotelId});
  final String hotelId;
  @override
  ConsumerState<_Board> createState() => _BoardState();
}

class _BoardState extends ConsumerState<_Board> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _post() async {
    final t = _c.text.trim();
    if (t.isEmpty) return;
    _c.clear();
    final ok = await guarded(context, () => ref.read(hotelRepositoryProvider).post(widget.hotelId, t));
    if (ok) ref.invalidate(hotelBoardProvider(widget.hotelId));
  }

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(hotelBoardProvider(widget.hotelId));
    return Column(
      children: [
        Expanded(
          child: AsyncListView<BoardPost>(
            value: board,
            onRefresh: () async => ref.refresh(hotelBoardProvider(widget.hotelId).future),
            emptyTitle: 'The board is quiet',
            emptyMessage: 'Ask "Anyone want dinner?"',
            emptyIcon: Icons.forum_outlined,
            itemBuilder: (_, p) => Card(
              child: ListTile(
                leading: const Icon(Icons.theater_comedy_outlined),
                title: Text(p.message),
                subtitle: Text('Anonymous guest at ${p.createdAt.hour.toString().padLeft(2, '0')}:${p.createdAt.minute.toString().padLeft(2, '0')}'),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  key: const Key('board_input'),
                  controller: _c,
                  maxLength: 280,
                  decoration: const InputDecoration(hintText: 'Anyone want dinner?', counterText: ''),
                  onSubmitted: (_) => _post(),
                ),
              ),
              IconButton.filled(key: const Key('board_send'), tooltip: 'Post to the board', onPressed: _post, icon: const Icon(Icons.send)),
            ]),
          ),
        ),
      ],
    );
  }
}

class _Drinks extends ConsumerWidget {
  const _Drinks({required this.hotelId});
  final String hotelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drinks = ref.watch(hotelDrinksProvider(hotelId));
    return AsyncListView<String>(
      value: drinks,
      onRefresh: () async => ref.refresh(hotelDrinksProvider(hotelId).future),
      emptyTitle: 'No drinks yet',
      emptyMessage: 'Tap a guest in the Guests tab to buy them a drink.',
      emptyIcon: Icons.local_bar_outlined,
      itemBuilder: (c, id) => Card(
        child: ListTile(
          leading: const Icon(Icons.local_bar),
          title: const Text('Someone bought you a drink'),
          subtitle: const Text('Anonymous guest'),
          trailing: IconButton(
            key: Key('report_drink_$id'),
            tooltip: 'Report this drink',
            icon: const Icon(Icons.flag_outlined),
            onPressed: () async {
              final reason = await pickReportReason(c);
              if (reason == null || !c.mounted) return;
              final ok = await guarded(c, () => ref.read(hotelRepositoryProvider).reportDrink(id, reason));
              if (ok && c.mounted) showMessage(c, 'Reported. We will look into it, and you will not be told who sent it.');
            },
          ),
        ),
      ),
    );
  }
}

/// The empty page: one picture, one line, and the one thing to do.
class _NoVenue extends StatelessWidget {
  const _NoVenue({required this.onFind, required this.busy});
  final VoidCallback onFind;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(children: [
      const EmptyEmblem(icon: Icons.location_searching, light: ModeLight.lamplight),
      const SizedBox(height: 24),
      Text('No venue detected', style: t.textTheme.headlineSmall, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text(
        'Tap \'Find my venue\' when you are at a hotel, resort, festival or conference.',
        style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 22),
      AppButton(key: const Key('detect'), label: 'Find my venue', icon: Icons.my_location, busy: busy, onPressed: onFind, light: ModeLight.lamplight),
    ]);
  }
}

/// A venue found near you, with the one thing to do about it.
class _VenueCard extends StatelessWidget {
  const _VenueCard({required this.hotel, required this.busy, required this.disabled, required this.onCheckIn});
  final Hotel hotel;
  final bool busy;
  final bool disabled;
  final VoidCallback onCheckIn;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    const light = ModeLight.lamplight;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: t.colorScheme.outlineVariant),
      ),
      child: Row(children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: light.gradient),
          child: Icon(Icons.apartment, color: light.ink, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(hotel.name, style: t.textTheme.titleMedium),
            const SizedBox(height: 2),
            Text('Check in to meet guests here', style: t.textTheme.bodySmall),
          ]),
        ),
        const SizedBox(width: 8),
        FilledButton(
          key: Key('checkin_${hotel.id}'),
          onPressed: disabled ? null : onCheckIn,
          style: FilledButton.styleFrom(minimumSize: const Size(92, 44), backgroundColor: light.solid, foregroundColor: Colors.white),
          child: busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(AppLocalizations.of(context)?.sCheckIn ?? 'Check in'),
        ),
      ]),
    );
  }
}

/// What Hotel mode promises, in three lines. People are about to share where
/// they are, so the promises sit on the page, not behind a link.
class _Promises extends StatelessWidget {
  const _Promises();

  static const items = [
    (Icons.visibility_off_outlined, 'Anonymous by default', 'Nobody sees your name or photos until you both choose to reveal.'),
    (Icons.apartment_outlined, 'Only people at your venue', 'You see guests who checked in where you are, and no one else.'),
    (Icons.auto_delete_outlined, 'Gone 24 hours after checkout', 'Chats, matches, gifts and posts from your stay are deleted.'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    const light = ModeLight.lamplight;
    return Column(key: const Key('hotel_promises'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('How it protects you', style: t.textTheme.titleLarge),
      const SizedBox(height: 14),
      for (final (icon, title, text) in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: light.wash(t.brightness), border: Border.all(color: light.solid.withValues(alpha: 0.28))),
              child: Icon(icon, size: 20, color: t.brightness == Brightness.dark ? light.start : light.solid),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: t.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(text, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ]),
            ),
          ]),
        ),
    ]);
  }
}

/// While checked in, one quiet line that says you are still anonymous.
class _StayStatus extends StatelessWidget {
  const _StayStatus();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    const light = ModeLight.lamplight;
    return Padding(
      key: const Key('stay_status'),
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
      child: Row(children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, gradient: light.gradient)),
        const SizedBox(width: 10),
        Expanded(child: Text("You're checked in and anonymous to other guests", style: t.textTheme.bodySmall)),
      ]),
    );
  }
}

/// Hotel mode's own light (Lamplight): the one place this screen uses colour.
class _HotelIntro extends StatelessWidget {
  const _HotelIntro();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    const light = ModeLight.lamplight;
    return Container(
      key: const Key('hotel_intro'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: light.wash(t.brightness),
        borderRadius: BorderRadius.circular(Radii.hero),
        border: Border.all(color: light.solid.withValues(alpha: 0.3)),
      ),
      // The icon sits beside the title only, so the explanation can use the card's
      // full width instead of a narrow column (it took a third of a small screen).
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: light.gradient,
                  boxShadow: [BoxShadow(color: light.solid.withValues(alpha: 0.4), blurRadius: 16, offset: const Offset(0, 6))],
                ),
                child: Icon(Icons.hotel_outlined, color: light.ink, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(child: Text('Meet people staying where you are', style: t.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 10),
          Text('Anonymous by default. Your stay data auto-deletes 24h after checkout, except a private note of drinks you send, kept 30 days so a drink can be reported.', style: t.textTheme.bodyMedium),
        ],
      ),
    );
  }
}

/// Say what kind of traveller you are tonight, and filter the guest list by it.
class _MoodBar extends ConsumerStatefulWidget {
  const _MoodBar({required this.myMood});
  final String myMood;

  @override
  ConsumerState<_MoodBar> createState() => _MoodBarState();
}

class _MoodBarState extends ConsumerState<_MoodBar> {
  late String _mine = widget.myMood;

  Future<void> _pick(String mood) async {
    final next = _mine == mood ? '' : mood;
    if (await guarded(context, () => ref.read(hotelRepositoryProvider).setMood(next)) && mounted) {
      setState(() => _mine = next);
      ref.invalidate(currentStayProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final filter = ref.watch(hotelMoodFilterProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('I am here as', style: t.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final e in travelMoods.entries)
            ChoiceChip(key: Key('my_mood_${e.key}'), label: Text(e.value), selected: _mine == e.key, onSelected: (_) => _pick(e.key)),
        ]),
        const SizedBox(height: 10),
        Text('Show guests who are', style: t.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 4, children: [
          ChoiceChip(key: const Key('filter_all'), label: Text(AppLocalizations.of(context)?.sEveryone ?? 'Everyone'), selected: filter.isEmpty, onSelected: (_) => ref.read(hotelMoodFilterProvider.notifier).set('')),
          for (final e in travelMoods.entries)
            ChoiceChip(
              key: Key('filter_${e.key}'),
              label: Text(e.value),
              selected: filter == e.key,
              onSelected: (_) => ref.read(hotelMoodFilterProvider.notifier).set(filter == e.key ? '' : e.key),
            ),
        ]),
      ]),
    );
  }
}
