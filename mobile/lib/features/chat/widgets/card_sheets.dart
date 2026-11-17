import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../data/chat_models.dart';

/// What the person filled in for a date invite.
class InviteDraft {
  const InviteDraft(this.title, this.at, this.place);
  final String title;
  final DateTime at;
  final String place;
}

/// What the person filled in for a poll.
class PollDraft {
  const PollDraft(this.question, this.options);
  final String question;
  final List<String> options;
}

/// Asks for a name, a time and (optionally) a place, and returns the draft.
Future<InviteDraft?> showInviteSheet(BuildContext context, {DateTime? now}) => showModalBottomSheet<InviteDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
        child: _InviteForm(now: now ?? DateTime.now()),
      ),
    );

class _InviteForm extends StatefulWidget {
  const _InviteForm({required this.now});
  final DateTime now;
  @override
  State<_InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends State<_InviteForm> {
  final _title = TextEditingController(text: 'Coffee');
  final _place = TextEditingController();
  late DateTime _at = DateTime(widget.now.year, widget.now.month, widget.now.day, 19).add(const Duration(days: 1));

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: widget.now,
      lastDate: widget.now.add(const Duration(days: 180)),
    );
    if (d != null) setState(() => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute));
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t != null) setState(() => _at = DateTime(_at.year, _at.month, _at.day, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final inPast = !_at.isAfter(widget.now);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Plan a date', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(key: const Key('invite_title'), controller: _title, maxLength: 40, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'What', counterText: '')),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('invite_day'),
                  onPressed: _pickDay,
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                  label: Text(DateFormat('EEE d MMM').format(_at)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('invite_time'),
                  onPressed: _pickTime,
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text(DateFormat('h:mm a').format(_at)),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            TextField(key: const Key('invite_place'), controller: _place, maxLength: 60, decoration: const InputDecoration(labelText: 'Where (optional)', counterText: '')),
            if (inPast) Text('Pick a time in the future.', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('invite_send'),
                onPressed: inPast || _title.text.trim().isEmpty ? null : () => Navigator.pop(context, InviteDraft(_title.text.trim(), _at, _place.text.trim())),
                child: const Text('Send invite'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for a question and two to four options.
Future<PollDraft?> showPollSheet(BuildContext context) => showModalBottomSheet<PollDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom), child: const _PollForm()),
    );

class _PollForm extends StatefulWidget {
  const _PollForm();
  @override
  State<_PollForm> createState() => _PollFormState();
}

class _PollFormState extends State<_PollForm> {
  final _q = TextEditingController();
  final _opts = [TextEditingController(), TextEditingController()];

  @override
  void dispose() {
    _q.dispose();
    for (final c in _opts) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _ready => _q.text.trim().isNotEmpty && _opts.where((c) => c.text.trim().isNotEmpty).length >= 2;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Quick poll', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(key: const Key('poll_question'), controller: _q, maxLength: 80, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Question', counterText: '')),
            for (var i = 0; i < _opts.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(key: Key('poll_option_$i'), controller: _opts[i], maxLength: 40, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: 'Option ${i + 1}', counterText: '')),
              ),
            if (_opts.length < 4)
              TextButton.icon(
                key: const Key('poll_add_option'),
                onPressed: () => setState(() => _opts.add(TextEditingController())),
                icon: const Icon(Icons.add),
                label: const Text('Add an option'),
              ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('poll_send'),
                onPressed: _ready ? () => Navigator.pop(context, PollDraft(_q.text.trim(), [for (final c in _opts) c.text.trim()])) : null,
                child: const Text('Send poll'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small dialog to change the text of a sent message.
Future<String?> showEditDialog(BuildContext context, ChatMessage m) =>
    showDialog<String>(context: context, builder: (_) => _EditDialog(initial: m.text));

class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.initial});
  final String initial;
  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose(); // after the dialog has finished closing, not before
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Edit message'),
        content: TextField(key: const Key('edit_field'), controller: _c, autofocus: true, minLines: 1, maxLines: 5, maxLength: 4000, decoration: const InputDecoration(counterText: '')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(key: const Key('edit_save'), onPressed: () => Navigator.pop(context, _c.text), child: const Text('Save')),
        ],
      );
}
