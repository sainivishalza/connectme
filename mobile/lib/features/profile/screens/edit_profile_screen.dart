import 'package:flutter/material.dart';
import '../../../l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/models.dart';
import '../../../core/theme/spacing.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/brand_hero.dart';
import '../../../shared/widgets/settings_kit.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/app_snack.dart';
import '../../../shared/widgets/states.dart';
import '../profile_repository.dart';
import '../../chapters/widgets/chapters_section.dart';
import '../../videos/widgets/reel_section.dart';
import '../widgets/photo_manager.dart';
import '../widgets/voice_intro_section.dart';

class EditProfileScreen extends ConsumerWidget {
  const EditProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    return LightWash(
      strength: 0.3,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(backgroundColor: Colors.transparent, title: Text(AppLocalizations.of(context)?.sEditProfile ?? 'Edit profile')),
        body: me.when(
          loading: () => const SkeletonList(count: 4),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(meProvider)),
          data: (p) => EditProfileForm(profile: p),
        ),
      ),
    );
  }
}

class EditProfileForm extends ConsumerStatefulWidget {
  const EditProfileForm({super.key, required this.profile});
  final OwnProfile profile;
  @override
  ConsumerState<EditProfileForm> createState() => _EditProfileFormState();
}

class _EditProfileFormState extends ConsumerState<EditProfileForm> {
  late final _name = TextEditingController(text: widget.profile.displayName);
  late final _bio = TextEditingController(text: widget.profile.bio);
  late final _intro = TextEditingController(text: widget.profile.intro);
  late final _mood = TextEditingController(text: widget.profile.mood);
  late final _tagInput = TextEditingController();
  late List<String> _tags = [...widget.profile.tags];
  late String _gender = widget.profile.gender;
  late String _lookingFor = widget.profile.lookingFor;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _bio, _intro, _mood, _tagInput]) {
      c.dispose();
    }
    super.dispose();
  }

  void _addTag() {
    final t = _tagInput.text.trim().toLowerCase();
    if (t.isEmpty || _tags.contains(t) || _tags.length >= 10) return;
    setState(() {
      _tags = [..._tags, t];
      _tagInput.clear();
    });
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final ok = await guarded(context, () async {
      await ref.read(profileRepositoryProvider).update({
        'display_name': _name.text,
        'bio': _bio.text,
        'intro': _intro.text,
        'mood': _mood.text,
        'tags': _tags,
        if (_gender.isNotEmpty) 'gender': _gender,
        if (_lookingFor.isNotEmpty) 'looking_for': _lookingFor,
      });
      ref.invalidate(meProvider);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      showMessage(context, 'Profile saved');
      context.pop();
    }
  }

  Future<void> _addPhoto() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2048, imageQuality: 90);
    if (x == null || !mounted) return;
    final bytes = await x.readAsBytes();
    if (!mounted) return;
    await guarded(context, () async {
      await ref.read(profileRepositoryProvider).uploadPhoto(bytes, x.name);
      ref.invalidate(meProvider);
    });
  }

  Future<void> _share() async {
    final ok = await guarded(context, () async {
      await shareLocation(ref);
      ref.invalidate(meProvider);
    });
    if (ok && mounted) showMessage(context, 'Location updated');
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final t = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.screen, Space.x2, Space.screen, Space.x10),
      children: [
        const SettingsHeading('Photos'),
        SettingsGroup(children: [
          Padding(
            padding: const EdgeInsets.all(Space.x4),
            child: PhotoManager(photos: p.photos, onAdd: _addPhoto, onChanged: () => ref.invalidate(meProvider)),
          ),
        ]),
        const SizedBox(height: Space.x5),
        VoiceIntroSection(profile: p),
        const SizedBox(height: Space.x4),
        ReelSection(myRef: p.ref),
        const SizedBox(height: Space.x4),
        const ChaptersSection(),
        const SettingsHeading('About you'),
        SettingsGroup(children: [
          Padding(
            padding: const EdgeInsets.all(Space.x4),
            child: Column(children: [
              TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name'), maxLength: 50),
              TextField(controller: _intro, decoration: const InputDecoration(labelText: 'One-line intro'), maxLength: 140),
              TextField(controller: _bio, decoration: const InputDecoration(labelText: 'Bio'), maxLines: 4, maxLength: 500),
              TextField(controller: _mood, decoration: const InputDecoration(labelText: 'Status', helperText: 'A short line everyone can see'), maxLength: 50),
            ]),
          ),
        ]),
        const SettingsHeading('Who you want to meet'),
        SettingsGroup(children: [
          Padding(
            padding: const EdgeInsets.all(Space.x4),
            child: Column(children: [
              DropdownButtonFormField<String>(
                initialValue: _gender.isEmpty ? null : _gender,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'I am'),
                items: const [
                  DropdownMenuItem(value: 'woman', child: Text('Woman')),
                  DropdownMenuItem(value: 'man', child: Text('Man')),
                  DropdownMenuItem(value: 'nonbinary', child: Text('Non-binary')),
                  DropdownMenuItem(value: 'other', child: Text('Other')),
                ],
                onChanged: (v) => setState(() => _gender = v ?? ''),
              ),
              const SizedBox(height: Space.x4),
              DropdownButtonFormField<String>(
                initialValue: _lookingFor.isEmpty ? null : _lookingFor,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Looking for'),
                items: const [
                  DropdownMenuItem(value: 'women', child: Text('Women')),
                  DropdownMenuItem(value: 'men', child: Text('Men')),
                  DropdownMenuItem(value: 'everyone', child: Text('Everyone')),
                ],
                onChanged: (v) => setState(() => _lookingFor = v ?? ''),
              ),
            ]),
          ),
        ]),
        const SettingsHeading('Interests'),
        const SettingsNote('Shown even when you are incognito.'),
        const SizedBox(height: Space.x2),
        SettingsGroup(children: [
          Padding(
            padding: const EdgeInsets.all(Space.x4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (_tags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.x2),
                  child: Wrap(
                    spacing: Space.x2,
                    children: [
                      for (final tag in _tags) InputChip(label: Text(tag), onDeleted: () => setState(() => _tags = _tags.where((x) => x != tag).toList())),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('tag_input'),
                      controller: _tagInput,
                      decoration: const InputDecoration(labelText: 'Add an interest'),
                      onSubmitted: (_) => _addTag(),
                    ),
                  ),
                  IconButton(tooltip: 'Add', onPressed: _addTag, icon: const Icon(Icons.add)),
                ],
              ),
            ]),
          ),
        ]),
        const SettingsHeading('Location'),
        SettingsGroup(indent: 60, children: [
          ListTile(
            leading: const Icon(Icons.my_location),
            title: Text(p.hasLocation ? 'Update my location' : 'Share my location'),
            subtitle: Text('Others only ever see a rough distance.', style: t.textTheme.bodySmall),
            onTap: _share,
          ),
        ]),
        const SizedBox(height: Space.x6),
        AppButton(key: const Key('save_profile'), label: 'Save', busy: _busy, onPressed: _save),
      ],
    );
  }
}
