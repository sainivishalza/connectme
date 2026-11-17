import 'package:material_ui/material_ui.dart';

enum AttachKind { photo, camera, video, recordVideo, gif, invite, poll }

/// What to send, and whether it can be opened only once.
class AttachChoice {
  const AttachChoice(this.kind, {this.viewOnce = false});
  final AttachKind kind;
  final bool viewOnce;
}

/// The "send a photo or video" sheet. [canViewOnce] is false in group chats,
/// where "once" would mean "once for whoever looks first".
Future<AttachChoice?> showAttachSheet(
  BuildContext context, {
  required bool canViewOnce,
  bool canCards = false,
}) => showModalBottomSheet<AttachChoice>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _AttachSheet(canViewOnce: canViewOnce, canCards: canCards),
);

class _AttachSheet extends StatefulWidget {
  const _AttachSheet({required this.canViewOnce, required this.canCards});
  final bool canViewOnce;
  final bool canCards;

  @override
  State<_AttachSheet> createState() => _AttachSheetState();
}

class _AttachSheetState extends State<_AttachSheet> {
  bool _once = false;

  Widget _option(AttachKind k, IconData icon, String label) => InkWell(
    key: Key('attach_${k.name}'),
    borderRadius: BorderRadius.circular(16),
    onTap: () => Navigator.of(context).pop(AttachChoice(k, viewOnce: _once)),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(radius: 26, child: Icon(icon)),
          const SizedBox(height: 6),
          Text(label, style: Theme.of(context).textTheme.labelLarge),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      // Scrolls, so nothing is cut off on a short screen or at a large text size.
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceEvenly,
                children: [
                  _option(AttachKind.photo, Icons.photo_outlined, 'Photo'),
                  _option(
                    AttachKind.camera,
                    Icons.photo_camera_outlined,
                    'Camera',
                  ),
                  _option(
                    AttachKind.video,
                    Icons.video_library_outlined,
                    'Video',
                  ),
                  _option(
                    AttachKind.recordVideo,
                    Icons.videocam_outlined,
                    'Record',
                  ),
                ],
              ),
              Wrap(
                alignment: WrapAlignment.spaceEvenly,
                children: [
                  _option(AttachKind.gif, Icons.gif_box_outlined, 'GIF'),
                  if (widget.canCards) ...[
                    _option(
                      AttachKind.invite,
                      Icons.event_available_outlined,
                      'Plan a date',
                    ),
                    _option(AttachKind.poll, Icons.poll_outlined, 'Poll'),
                  ],
                ],
              ),
              if (widget.canViewOnce)
                SwitchListTile(
                  key: const Key('attach_view_once'),
                  secondary: const Icon(Icons.looks_one_outlined),
                  title: const Text('View once'),
                  subtitle: const Text(
                    'They can open it one time, then it is gone',
                  ),
                  value: _once,
                  onChanged: (v) => setState(() => _once = v),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
