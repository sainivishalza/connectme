import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../../../core/screen_security.dart';
import '../voice/voice_bubble.dart';

/// Full-screen photo or video. For a view-once message the window is marked
/// secure while it is open (screenshots and screen recording are blocked on
/// Android) and the decrypted bytes are dropped when it closes.
class MediaViewer extends StatefulWidget {
  const MediaViewer({super.key, required this.bytes, required this.video, this.viewOnce = false, this.voiceMime, this.voiceSeconds = 0});
  final Uint8List bytes;
  final bool video;
  final bool viewOnce;

  /// Set for a voice note: it is played instead of shown.
  final String? voiceMime;
  final int voiceSeconds;

  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<MediaViewer> {
  VideoPlayerController? _video;
  File? _file;
  String? _problem;

  @override
  void initState() {
    super.initState();
    if (widget.viewOnce) ScreenSecurity.enable();
    if (widget.video) _startVideo();
  }

  Future<void> _startVideo() async {
    if (kIsWeb) {
      setState(() => _problem = 'Open this video in the ConnectMe app on your phone.');
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/clip-${DateTime.now().microsecondsSinceEpoch}.mp4');
      await f.writeAsBytes(widget.bytes, flush: true);
      _file = f;
      final c = VideoPlayerController.file(f);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      c.addListener(() {
        if (mounted) setState(() {});
      });
      setState(() => _video = c);
      await c.play();
    } catch (_) {
      if (mounted) setState(() => _problem = "This video can't be played on this device.");
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    final f = _file;
    if (f != null) {
      // The clip was written to a temporary file only to be played.
      f.delete().catchError((_) => f);
    }
    if (widget.viewOnce) ScreenSecurity.disable();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final v = _video;
    Widget content;
    if (_problem != null) {
      content = Padding(
        padding: const EdgeInsets.all(24),
        child: Text(_problem!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
      );
    } else if (widget.voiceMime != null) {
      content = Padding(
        padding: const EdgeInsets.all(24),
        child: VoicePlayback(seconds: widget.voiceSeconds, mime: widget.voiceMime!, color: Colors.white, load: () async => widget.bytes),
      );
    } else if (widget.video) {
      content = v == null
          ? const CircularProgressIndicator()
          : GestureDetector(
              key: const Key('video_surface'),
              onTap: () => v.value.isPlaying ? v.pause() : v.play(),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v)),
                  if (!v.value.isPlaying) const Icon(Icons.play_circle_fill, size: 72, color: Colors.white70),
                ],
              ),
            );
    } else {
      content = InteractiveViewer(child: Image.memory(widget.bytes, fit: BoxFit.contain));
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: widget.viewOnce ? const Text('View once') : null,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: Center(child: content)),
            if (v != null) VideoProgressIndicator(v, allowScrubbing: true, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8)),
            if (widget.viewOnce)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Text(
                  key: const Key('view_once_note'),
                  ScreenSecurity.supported
                      ? 'This disappears when you close it. Screenshots are blocked.'
                      : "This disappears when you close it. This device can't block screenshots, so only share what you trust them with.",
                  textAlign: TextAlign.center,
                  style: t.textTheme.bodySmall?.copyWith(color: Colors.white70),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
