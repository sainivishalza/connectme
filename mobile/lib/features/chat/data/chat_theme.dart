import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat_providers.dart' show secretStoreProvider;

/// A chat background: a soft two-colour wash, in a light and a dark version so
/// bubbles and text stay readable in either theme.
class ChatWallpaper {
  const ChatWallpaper(this.id, this.name, this.light, this.dark);
  final String id;
  final String name;
  final List<Color> light;
  final List<Color> dark;

  List<Color> colors(Brightness b) => b == Brightness.dark ? dark : light;

  /// Null for the plain background.
  Gradient? gradient(Brightness b) {
    final c = colors(b);
    if (c.isEmpty) return null;
    return LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c);
  }
}

const chatWallpapers = <ChatWallpaper>[
  ChatWallpaper('none', 'Plain', [], []),
  ChatWallpaper('blush', 'Blush', [Color(0xFFFFF1F2), Color(0xFFFFE4E8)], [Color(0xFF2A1A1E), Color(0xFF331F25)]),
  ChatWallpaper('sunset', 'Sunset', [Color(0xFFFFF4E5), Color(0xFFFFE0E6)], [Color(0xFF2B2018), Color(0xFF301C26)]),
  ChatWallpaper('ocean', 'Ocean', [Color(0xFFE8F6FB), Color(0xFFD9ECF7)], [Color(0xFF13222B), Color(0xFF162B38)]),
  ChatWallpaper('forest', 'Forest', [Color(0xFFEAF6EC), Color(0xFFDDEFE3)], [Color(0xFF14231A), Color(0xFF182B20)]),
  ChatWallpaper('lavender', 'Lavender', [Color(0xFFF2EDFB), Color(0xFFE7E0F8)], [Color(0xFF1E1A2B), Color(0xFF261F38)]),
  ChatWallpaper('sand', 'Sand', [Color(0xFFF8F2E7), Color(0xFFF1E8D6)], [Color(0xFF25211A), Color(0xFF2D271C)]),
  ChatWallpaper('midnight', 'Midnight', [Color(0xFFE3E7F2), Color(0xFFD0D6E8)], [Color(0xFF0E1220), Color(0xFF151B33)]),
];

ChatWallpaper wallpaperById(String? id) => chatWallpapers.firstWhere((w) => w.id == id, orElse: () => chatWallpapers.first);

/// The wallpaper chosen for one conversation. It is a per-phone choice, kept in
/// the same local store as other chat settings; the other person never sees it.
final chatWallpaperProvider = AsyncNotifierProvider.family<ChatWallpaperController, String, String>(ChatWallpaperController.new);

class ChatWallpaperController extends AsyncNotifier<String> {
  ChatWallpaperController(this.convId);
  final String convId;
  String get _k => 'chat.wallpaper.$convId';

  @override
  Future<String> build() async {
    try {
      return wallpaperById(await ref.read(secretStoreProvider).read(_k)).id;
    } catch (_) {
      return 'none';
    }
  }

  Future<void> choose(String id) async {
    final w = wallpaperById(id);
    state = AsyncData(w.id);
    final s = ref.read(secretStoreProvider);
    if (w.id == 'none') {
      await s.delete(_k);
    } else {
      await s.write(_k, w.id);
    }
  }
}

/// Paints the chosen wallpaper behind a conversation.
class ChatWallpaperBackground extends ConsumerWidget {
  const ChatWallpaperBackground({super.key, required this.convId, required this.child});
  final String convId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(chatWallpaperProvider(convId)).value ?? 'none';
    final g = wallpaperById(id).gradient(Theme.of(context).brightness);
    if (g == null) return child;
    return DecoratedBox(key: Key('wallpaper_bg_$id'), decoration: BoxDecoration(gradient: g), child: child);
  }
}

/// A sheet of swatches to pick from; returns the chosen wallpaper's id.
Future<String?> showWallpaperSheet(BuildContext context, {required String current}) => showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Chat theme', style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text('Only you see this.', style: Theme.of(c).textTheme.bodySmall),
              const SizedBox(height: 14),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (final w in chatWallpapers)
                    Semantics(
                      button: true,
                      selected: w.id == current,
                      label: w.name,
                      child: InkWell(
                        key: Key('wallpaper_${w.id}'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.pop(c, w.id),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Container(
                            width: 64,
                            height: 84,
                            decoration: BoxDecoration(
                              gradient: w.gradient(Theme.of(c).brightness),
                              color: w.id == 'none' ? Theme.of(c).colorScheme.surface : null,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: w.id == current ? Theme.of(c).colorScheme.primary : Theme.of(c).colorScheme.outlineVariant,
                                width: w.id == current ? 3 : 1,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(w.name, style: Theme.of(c).textTheme.labelSmall),
                        ]),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
