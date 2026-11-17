import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import '../../../shared/widgets/pill_tabs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat_controller.dart';
import '../data/chat_models.dart';
import 'media_viewer.dart';

/// Every photo and video in this chat in one place, newest first. View-once
/// items never appear here: they are gone once opened.
class MediaGalleryScreen extends ConsumerStatefulWidget {
  const MediaGalleryScreen({super.key, required this.convId, this.group = false});
  final String convId;
  final bool group;

  /// The messages that belong in the gallery.
  static List<ChatMessage> galleryOf(Iterable<ChatMessage> all, MsgKind kind) => [
        for (final m in all.toList().reversed)
          if (m.kind == kind && !m.viewOnce && m.mediaId != null && m.mediaKey != null) m,
      ];

  @override
  ConsumerState<MediaGalleryScreen> createState() => _MediaGalleryScreenState();
}

class _MediaGalleryScreenState extends ConsumerState<MediaGalleryScreen> {
  final _loads = <String, Future<Uint8List>>{};

  ConvKey get _key => (id: widget.convId, group: widget.group);

  Future<Uint8List> _bytes(ChatMessage m) => _loads.putIfAbsent(m.id, () => ref.read(chatControllerProvider(_key).notifier).openAttachment(m));

  Future<void> _open(ChatMessage m) async {
    try {
      final bytes = await _bytes(m);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => MediaViewer(bytes: bytes, video: m.kind == MsgKind.video),
      ));
    } catch (_) {
      _loads.remove(m.id);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Couldn't open it. Check your connection.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final msgs = ref.watch(chatControllerProvider(_key)).value?.visible(DateTime.now()) ?? const <ChatMessage>[];
    final photos = MediaGalleryScreen.galleryOf(msgs, MsgKind.image);
    final videos = MediaGalleryScreen.galleryOf(msgs, MsgKind.video);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Photos and videos'),
          bottom: PillTabBar(tabs: [Tab(key: const Key('tab_photos'), text: 'Photos (${photos.length})'), Tab(key: const Key('tab_videos'), text: 'Videos (${videos.length})')]),
        ),
        body: TabBarView(children: [
          _grid(photos, 'No photos in this chat yet.', video: false),
          _grid(videos, 'No videos in this chat yet.', video: true),
        ]),
      ),
    );
  }

  Widget _grid(List<ChatMessage> items, String empty, {required bool video}) {
    if (items.isEmpty) return Center(child: Text(empty, key: Key(video ? 'gallery_empty_videos' : 'gallery_empty_photos')));
    final shown = items.take(120).toList(); // a long chat should not download everything at once
    return GridView.builder(
      padding: const EdgeInsets.all(4),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 130, mainAxisSpacing: 4, crossAxisSpacing: 4),
      itemCount: shown.length,
      itemBuilder: (_, i) {
        final m = shown[i];
        return InkWell(
          key: Key('gallery_${m.id}'),
          onTap: () => _open(m),
          child: video ? _VideoCell(message: m) : _PhotoCell(load: () => _bytes(m)),
        );
      },
    );
  }
}

class _PhotoCell extends StatelessWidget {
  const _PhotoCell({required this.load});
  final Future<Uint8List> Function() load;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
        future: load(),
        builder: (c, s) {
          if (s.hasError) return const ColoredBox(color: Colors.black12, child: Icon(Icons.broken_image_outlined));
          if (!s.hasData) return const ColoredBox(color: Colors.black12, child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))));
          return Image.memory(s.data!, fit: BoxFit.cover, cacheWidth: 300, gaplessPlayback: true);
        },
      );
}

class _VideoCell extends StatelessWidget {
  const _VideoCell({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final s = int.tryParse(message.text) ?? 0;
    return ColoredBox(
      color: Colors.black87,
      child: Stack(alignment: Alignment.center, children: [
        const Icon(Icons.play_circle_fill, color: Colors.white, size: 38),
        if (s > 0) Positioned(right: 6, bottom: 4, child: Text('${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}', style: const TextStyle(color: Colors.white, fontSize: 11))),
      ]),
    );
  }
}
