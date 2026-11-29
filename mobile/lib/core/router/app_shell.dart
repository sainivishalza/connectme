import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/calls/incoming_call_watcher.dart';
import '../../features/chat/data/chat_repository.dart' show conversationsProvider;
import '../../features/push/push_registrar.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/widgets/glass.dart';
import '../theme/tokens.dart';

/// The five main tabs. Each tab keeps its own navigation stack. The bar is a
/// floating ink pill: it sits on the page surface with a margin around it
/// rather than in a full-width toolbar.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  static const _items = [
    (Icons.favorite_border, Icons.favorite, 'Discover'),
    (Icons.hotel_outlined, Icons.hotel, 'Hotel'),
    (Icons.groups_outlined, Icons.groups, 'Groups'),
    (Icons.chat_bubble_outline, Icons.chat_bubble, 'Chats'),
    (Icons.person_outline, Icons.person, 'Profile'),
  ];

  /// Inside a conversation the bar is hidden, like every messaging app: the
  /// message box needs the room and a stray tap should not leave the chat.
  /// Side margin of the bar: narrower on a small screen.
  static double side(BuildContext context) => MediaQuery.sizeOf(context).width < 360 ? 10 : 20;

  static bool inConversation(String path) => RegExp(r'^/chats/[^/]+$').hasMatch(path);

  @override
  Widget build(BuildContext context) {
    final hideBar = inConversation(GoRouterState.of(context).uri.path);
    return PushRegistrar(
      child: IncomingCallWatcher(
      child: Scaffold(
      body: shell,
      bottomNavigationBar: hideBar ? null : SafeArea(
        top: false,
        child: Padding(
          // Less margin on a small screen, so each tab keeps room for its word.
          padding: EdgeInsets.fromLTRB(side(context), 0, side(context), 12),
          child: PillNav(
            index: shell.currentIndex,
            onSelect: (i) {
              // The tab stays alive, so a match made meanwhile is fetched when it is opened.
              if (_items[i].$3 == 'Chats') ProviderScope.containerOf(context).invalidate(conversationsProvider);
              shell.goBranch(i, initialLocation: i == shell.currentIndex);
            },
          ),
        ),
      ),
      ),
      ),
    );
  }
}

class PillNav extends StatelessWidget {
  const PillNav({super.key, required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final l = AppLocalizations.of(context);
    final names = [
      l?.navDiscover ?? AppShell._items[0].$3,
      l?.navHotel ?? AppShell._items[1].$3,
      l?.navGroups ?? AppShell._items[2].$3,
      l?.navChats ?? AppShell._items[3].$3,
      l?.navProfile ?? AppShell._items[4].$3,
    ];
    final bar = dark ? Palette.nightRaised : Palette.midnight;
    return GlassPanel(
      key: const Key('nav_glass'),
      tint: bar,
      opacity: 0.8,
      shadow: false,
      padding: const EdgeInsets.all(4),
      child: SizedBox(
        height: 56,
        child: Row(
        children: [
          for (var i = 0; i < AppShell._items.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == index,
                label: names[i],
                child: _NavItem(
                  key: Key('nav_item_$i'),
                  icon: i == index ? AppShell._items[i].$2 : AppShell._items[i].$1,
                  label: names[i],
                  selected: i == index,
                  onTap: () => onSelect(i),
                ),
              ),
            ),
        ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({super.key, required this.icon, required this.label, required this.selected, required this.onTap});
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.pill),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: selected ? Theme.of(context).colorScheme.secondaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(Radii.pill),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          // Icon and word together: an icon alone is a guess. The word is held
          // to a small size so a large system text setting cannot break the bar.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 22, color: selected ? Theme.of(context).colorScheme.onSecondaryContainer : Colors.white.withValues(alpha: 0.84)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, maxLines: 1, style: TextStyle(fontSize: 11, height: 1.1, fontWeight: selected ? FontWeight.w600 : FontWeight.w500, color: selected ? Theme.of(context).colorScheme.onSecondaryContainer : Colors.white.withValues(alpha: 0.84))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
