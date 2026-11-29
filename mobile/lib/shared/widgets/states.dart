import 'package:material_ui/material_ui.dart';
import '../../l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/tokens.dart';
import 'skeleton.dart';

/// Centered progress indicator.
class Loader extends StatelessWidget {
  const Loader({super.key});
  @override
  Widget build(BuildContext context) => const Center(child: CircularProgressIndicator());
}

/// Friendly empty state with an optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.title, this.message, this.icon = Icons.inbox_outlined, this.action, this.light = ModeLight.daylight});
  final String title;

  /// The light the picture wears: the screen's own mode where it has one.
  final ModeLight light;
  final String? message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmptyEmblem(icon: icon, light: light),
            const SizedBox(height: 26),
            Text(title, style: t.textTheme.headlineSmall, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 10),
              Text(message!, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// The mark above an empty state: the screen's icon in its mode's light, inside
/// a hairline ring. Quiet, so the words under it are what is read.
class EmptyEmblem extends StatelessWidget {
  const EmptyEmblem({super.key, required this.icon, this.light = ModeLight.daylight});
  final IconData icon;
  final ModeLight light;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: t.colorScheme.outlineVariant)),
      child: Icon(icon, size: 40, color: t.brightness == Brightness.dark ? light.start : light.solid),
    );
  }
}

/// Error state with retry. Shows the API message when there is one.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  static String messageOf(Object e) =>
      e is ApiException ? e.message : 'Something went wrong. Please try again.';

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.error_outline,
      title: 'Could not load',
      message: messageOf(error),
      action: onRetry == null ? null : OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: Text(AppLocalizations.of(context)?.sTryAgain ?? 'Try again')),
    );
  }
}

/// Renders an AsyncValue with loading / error / empty / data states and
/// pull-to-refresh, so every list screen behaves the same way.
class AsyncListView<T> extends StatelessWidget {
  const AsyncListView({
    super.key,
    required this.value,
    required this.onRefresh,
    required this.itemBuilder,
    required this.emptyTitle,
    this.emptyMessage,
    this.emptyIcon = Icons.inbox_outlined,
    this.emptyAction,
    this.padding = const EdgeInsets.all(16),
    this.columns = 1,
  });

  final AsyncValue<List<T>> value;
  final Future<void> Function() onRefresh;
  final Widget Function(BuildContext, T) itemBuilder;
  final String emptyTitle;
  final String? emptyMessage;
  final IconData emptyIcon;
  final Widget? emptyAction;
  final EdgeInsets padding;

  /// More than one lays the items out as a grid of 4:5 tiles; one is the plain list.
  final int columns;

  @override
  Widget build(BuildContext context) {
    if (!value.hasValue && value.isLoading) return columns > 1 ? SkeletonGrid(columns: columns) : const SkeletonList();
    if (!value.hasValue && value.hasError) {
      return ErrorView(error: value.error!, onRetry: () => onRefresh());
    }
    final items = value.value ?? <T>[];
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: items.isEmpty
          ? LayoutBuilder(
              builder: (context, c) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: c.maxHeight,
                  child: EmptyState(title: emptyTitle, message: emptyMessage, icon: emptyIcon, action: emptyAction),
                ),
              ),
            )
          : columns > 1
              ? GridView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: padding,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 4 / 5),
                  itemCount: items.length,
                  itemBuilder: (context, i) => itemBuilder(context, items[i]),
                )
              : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: padding,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (c, i) => itemBuilder(c, items[i]),
            ),
    );
  }
}
