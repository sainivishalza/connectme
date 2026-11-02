import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';

/// The app's tab row: a filled pill marks the open tab, instead of a thin
/// underline. Used wherever a screen has a few sibling views (Discover, a stay).
class PillTabBar extends StatelessWidget implements PreferredSizeWidget {
  const PillTabBar({super.key, required this.tabs, this.scrollable = false, this.controller});

  final List<Widget> tabs;

  /// True when the labels may not fit the width (they then scroll sideways).
  final bool scrollable;
  final TabController? controller;

  @override
  Size get preferredSize => const Size.fromHeight(kTextTabBarHeight);

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return TabBar(
      controller: controller,
      isScrollable: scrollable,
      tabAlignment: scrollable ? TabAlignment.start : TabAlignment.fill,
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: BoxDecoration(color: s.primary, borderRadius: BorderRadius.circular(Radii.pill)),
      indicatorPadding: const EdgeInsets.symmetric(vertical: 6),
      labelColor: s.onPrimary,
      unselectedLabelColor: s.onSurfaceVariant,
      dividerColor: Colors.transparent,
      labelPadding: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      tabs: tabs,
    );
  }
}
