import 'package:flutter/material.dart';

import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'app_feedback.dart';
import 'app_modal.dart';
import 'labeled_field.dart';
import 'leave_guard.dart';
import 'modern_button.dart';
import 'profile_avatar.dart';
import 'sheet_frame.dart';

/// Opens the sheet that edits the name, the photo, and a member's contact
/// email.
Future<void> showEditProfileSheet(BuildContext context) => showAppSheet<void>(
  context: context,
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

  late final String _openedName = _name.text;
  late final String _openedEmail = _email.text;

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
        _saveError = "Couldn't save your photo. Try again.";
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
        ? 'Enter a valid email address, such as name@example.com.'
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
          "Couldn't save your changes. Check your connection and try again.";
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final hasPhoto = hasProfilePhoto(_singleton.image);

    return LeaveGuard(
      changes: Listenable.merge([_name, _email]),
      isChanged: () => _name.text != _openedName || _email.text != _openedEmail,
      isSaving: _saving,
      title: 'Save your changes?',
      message: "Your changes to your profile haven't been saved.",
      saveLabel: 'Save changes',
      onSave: _save,
      discardLabel: 'Discard changes',
      child: SheetFrame(
        title: 'Edit profile',
        showsClose: false,
        action: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModernButton(
              text: 'Save changes',
              isLoading: _saving,
              onPressed: _save,
            ),
            const SizedBox(height: AppSpace.s2),
            TextActionButton(
              text: 'Cancel',
              onPressed: _saving ? null : () => Navigator.pop(context),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpace.s2,
                runSpacing: AppSpace.s2,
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
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextActionButton(
                        text: hasPhoto ? 'Change photo' : 'Add photo',
                        onPressed: _changingPhoto ? null : _changePhoto,
                      ),
                      if (hasPhoto)
                        TextActionButton(
                          text: 'Remove photo',
                          color: colors.textSecondary,
                          onPressed: _changingPhoto ? null : _removePhoto,
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s6),
              LabeledField(
                label: 'Name',
                child: TextField(
                  controller: _name,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.name],
                  textInputAction: _showEmail
                      ? TextInputAction.next
                      : TextInputAction.done,
                  style: textTheme.bodyLarge,
                  decoration: InputDecoration(
                    errorText: _nameError,
                    constraints: const BoxConstraints(
                      minHeight: AppSpace.control,
                    ),
                  ),
                  onChanged: (_) {
                    if (_nameError != null) setState(() => _nameError = null);
                  },
                  onSubmitted: _showEmail ? null : (_) => _save(),
                ),
              ),
              if (_showEmail) ...[
                const SizedBox(height: AppSpace.tight),
                LabeledField(
                  label: 'Contact email',
                  help:
                      "Changing it doesn't change the email you sign in with.",
                  child: TextField(
                    controller: _email,
                    enabled: !_saving,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.done,
                    style: textTheme.bodyLarge,
                    decoration: InputDecoration(
                      errorText: _emailError,
                      errorMaxLines: 3,
                      constraints: const BoxConstraints(
                        minHeight: AppSpace.control,
                      ),
                    ),
                    onChanged: (_) {
                      if (_emailError == null) return;
                      setState(() => _emailError = null);
                    },
                    onSubmitted: (_) => _save(),
                  ),
                ),
              ],
              if (_saveError != null) ...[
                const SizedBox(height: AppSpace.tight),
                SaveErrorLine(_saveError!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
