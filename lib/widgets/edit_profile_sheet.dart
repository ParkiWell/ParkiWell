import 'package:flutter/material.dart';

import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'modern_button.dart';
import 'profile_avatar.dart';
import 'sheet_frame.dart';

/// Opens the sheet that edits the name, the photo, and a member's contact
/// email.
Future<void> showEditProfileSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _EditProfileSheet(),
    );

class _EditProfileSheet extends StatefulWidget {
  const _EditProfileSheet();

  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  static final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  final _singleton = Singleton();
  late final _name = TextEditingController(
    text: _singleton.hasPersonalName ? _singleton.name : '',
  );
  late final _email = TextEditingController(
    text: _singleton.email == '[Email]' ? '' : _singleton.email,
  );

  /// A guest has no use for an email address here: it would look like a
  /// login and do nothing.
  late final bool _showEmail = !_singleton.isGuest;

  bool _saving = false;
  bool _changingPhoto = false;
  String? _nameError;
  String? _emailError;
  String? _saveError;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _changePhoto() async {
    HapticUtils.lightImpact();
    setState(() {
      _changingPhoto = true;
      _saveError = null;
    });
    final result = await pickProfilePhoto();
    _finishPhoto(result);
  }

  Future<void> _removePhoto() async {
    HapticUtils.lightImpact();
    setState(() {
      _changingPhoto = true;
      _saveError = null;
    });
    final removed = await removeProfilePhoto();
    _finishPhoto(removed ? PhotoChange.saved : PhotoChange.failed);
  }

  void _finishPhoto(PhotoChange result) {
    if (!mounted) return;
    if (result == PhotoChange.saved) HapticUtils.success();
    if (result == PhotoChange.failed) HapticUtils.error();
    setState(() {
      _changingPhoto = false;
      if (result == PhotoChange.failed) {
        _saveError = 'Your photo could not be saved. Try again.';
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final email = _email.text.trim();
    // Only a guest may go without a name. An account shows one.
    final nameError = name.isEmpty && !_singleton.isGuest
        ? 'Enter your name.'
        : null;
    final emailError =
        _showEmail && email.isNotEmpty && !_emailPattern.hasMatch(email)
        ? 'Enter an email address like name@example.com.'
        : null;
    if (nameError != null || emailError != null) {
      HapticUtils.error();
      setState(() {
        _nameError = nameError;
        _emailError = emailError;
      });
      return;
    }

    setState(() {
      _saving = true;
      _saveError = null;
    });
    final saved = await _singleton.updateUser(
      userName: name,
      // An empty field keeps the address already on file.
      userEmail: _showEmail && email.isNotEmpty ? email : null,
    );
    if (!mounted) return;
    if (saved) {
      HapticUtils.success();
      Navigator.pop(context);
      return;
    }
    HapticUtils.error();
    setState(() {
      _saving = false;
      _saveError =
          'Your changes could not be saved. Check your connection and try '
          'again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final hasPhoto = hasProfilePhoto(_singleton.image);

    return SheetFrame(
      title: 'Your profile',
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernButton(text: 'Save', isLoading: _saving, onPressed: _save),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Stack(
                  alignment: Alignment.center,
                  children: [
                    // The initials follow the name as it is typed.
                    ListenableBuilder(
                      listenable: _name,
                      builder: (context, _) => ProfileAvatar(
                        image: _singleton.image,
                        name: _name.text,
                        size: 88,
                      ),
                    ),
                    if (_changingPhoto) const CircularProgressIndicator(),
                  ],
                ),
                const SizedBox(width: AppSpace.tight),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextButton(
                        onPressed: _changingPhoto ? null : _changePhoto,
                        child: Text(hasPhoto ? 'Change photo' : 'Add a photo'),
                      ),
                      if (hasPhoto)
                        TextButton(
                          onPressed: _changingPhoto ? null : _removePhoto,
                          style: TextButton.styleFrom(
                            foregroundColor: colors.textSecondary,
                          ),
                          child: const Text('Remove photo'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _name,
              enabled: !_saving,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.name],
              textInputAction: _showEmail
                  ? TextInputAction.next
                  : TextInputAction.done,
              style: textTheme.bodyLarge,
              decoration: InputDecoration(
                labelText: 'Name',
                errorText: _nameError,
                constraints: const BoxConstraints(minHeight: AppSpace.control),
              ),
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
              onSubmitted: _showEmail ? null : (_) => _save(),
            ),
            if (_showEmail) ...[
              const SizedBox(height: AppSpace.tight),
              TextField(
                controller: _email,
                enabled: !_saving,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.done,
                style: textTheme.bodyLarge,
                decoration: InputDecoration(
                  labelText: 'Contact email',
                  helperText:
                      'You still sign in with the same email as before.',
                  helperMaxLines: 3,
                  errorText: _emailError,
                  errorMaxLines: 3,
                  constraints: const BoxConstraints(
                    minHeight: AppSpace.control,
                  ),
                ),
                onChanged: (_) {
                  if (_emailError != null) setState(() => _emailError = null);
                },
                onSubmitted: (_) => _save(),
              ),
            ],
            if (_saveError != null) ...[
              const SizedBox(height: AppSpace.tight),
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(AppIcons.warning, size: 22, color: colors.error),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _saveError!,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
