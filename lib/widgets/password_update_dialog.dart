import 'package:flutter/material.dart';

import '../services/auth_message.dart';
import '../services/cloud_backend_service.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'app_feedback.dart' show dialogTextInset;
import 'labeled_field.dart';
import 'modern_button.dart';

/// Asks for a new password after a recovery link. Returns true when it was
/// changed.
Future<bool?> showPasswordUpdateDialog(BuildContext context) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _PasswordUpdateDialog(),
  );
}

class _PasswordUpdateDialog extends StatefulWidget {
  const _PasswordUpdateDialog();

  @override
  State<_PasswordUpdateDialog> createState() => _PasswordUpdateDialogState();
}

class _PasswordUpdateDialogState extends State<_PasswordUpdateDialog> {
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _visible = false;
  bool _saving = false;
  String? _passwordError;
  String? _confirmationError;
  String? _saveError;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  /// An edit answers every message on screen, so all of them leave.
  void _clearErrors() {
    if (_passwordError == null &&
        _confirmationError == null &&
        _saveError == null) {
      return;
    }
    setState(() {
      _passwordError = null;
      _confirmationError = null;
      _saveError = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final password = _password.text;
    final tooShort = password.length < 8;
    final different = !tooShort && password != _confirmation.text;
    if (tooShort || different) {
      HapticUtils.error();
      setState(() {
        _passwordError = tooShort ? 'Use at least 8 characters.' : null;
        _confirmationError = different
            ? 'The passwords do not match. Type the new password again.'
            : null;
      });
      return;
    }

    setState(() {
      _saving = true;
      _saveError = null;
    });
    final updated = await Singleton().updatePassword(password);
    if (!mounted) return;
    if (updated) {
      HapticUtils.success();
      Navigator.pop(context, true);
      return;
    }
    HapticUtils.error();
    setState(() {
      _saving = false;
      _saveError = passwordNotSaved(CloudBackendService().lastAuthFailure);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    const fieldConstraints = BoxConstraints(minHeight: AppSpace.control);

    return AlertDialog(
      // The title and content scroll together when the keyboard or large
      // text leaves too little room.
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      title: Padding(
        padding: dialogTextInset(context),
        child: const Text('Choose a new password'),
      ),
      content: Padding(
        padding: dialogTextInset(context),
        child: AutofillGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Takes the full width that the dialog may have.
              const SizedBox(width: double.maxFinite, height: AppSpace.s2),
              LabeledField(
                label: 'New password',
                // The same words move to the message when they are missed.
                help: _passwordError == null
                    ? 'Use at least 8 characters.'
                    : null,
                child: TextField(
                  controller: _password,
                  enabled: !_saving,
                  obscureText: !_visible,
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.next,
                  style: textTheme.bodyLarge,
                  decoration: InputDecoration(
                    errorText: _passwordError,
                    errorMaxLines: 8,
                    constraints: fieldConstraints,
                    suffixIcon: IconButton(
                      tooltip: _visible ? 'Hide password' : 'Show password',
                      onPressed: _saving
                          ? null
                          : () {
                              HapticUtils.selectionClick();
                              setState(() => _visible = !_visible);
                            },
                      icon: Icon(_visible ? AppIcons.hide : AppIcons.show),
                    ),
                  ),
                  onChanged: (_) => _clearErrors(),
                ),
              ),
              const SizedBox(height: AppSpace.tight),
              LabeledField(
                label: 'Confirm new password',
                child: TextField(
                  controller: _confirmation,
                  enabled: !_saving,
                  obscureText: !_visible,
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.done,
                  style: textTheme.bodyLarge,
                  decoration: InputDecoration(
                    errorText: _confirmationError,
                    errorMaxLines: 8,
                    constraints: fieldConstraints,
                  ),
                  onSubmitted: (_) => _save(),
                  onChanged: (_) => _clearErrors(),
                ),
              ),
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
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpace.s6),
              ModernButton(
                text: 'Update password',
                isLoading: _saving,
                onPressed: _save,
              ),
              const SizedBox(height: AppSpace.s2),
              TextActionButton(
                text: 'Not now',
                onPressed: _saving ? null : () => Navigator.pop(context, false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
