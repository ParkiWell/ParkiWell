import 'dart:async';

import 'package:flutter/material.dart';
import 'package:terminate_restart/terminate_restart.dart';

import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import 'backup_file.dart';
import 'friendly_dates.dart';
import 'settings_widgets.dart';

Future<void> _restartApp() => TerminateRestart.instance.restartApp(
  options: const TerminateRestartOptions(terminate: false),
);

/// Deletes a member's account, or everything a guest keeps on this phone.
///
/// The page names what goes away and offers a copy first. The button stays
/// off until the person types DELETE: an unlocked phone or a tremor tap
/// must never be enough to destroy a medical history.
class ErasePage extends StatefulWidget {
  final bool isGuest;

  /// Replaced in tests.
  final Future<bool> Function()? erase;
  final Future<void> Function() restart;

  const ErasePage({
    super.key,
    required this.isGuest,
    this.erase,
    this.restart = _restartApp,
  });

  @override
  State<ErasePage> createState() => _ErasePageState();
}

class _ErasePageState extends State<ErasePage> {
  final _singleton = Singleton();
  final _confirmation = TextEditingController();
  bool _erasing = false;

  @override
  void dispose() {
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _erase() async {
    if (_erasing) return;
    _erasing = true;
    HapticUtils.mediumImpact();
    FocusManager.instance.primaryFocus?.unfocus();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    // The deletion runs here and not in the dialog builder, because a
    // builder can run more than once.
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ErasingDialog(isGuest: widget.isGuest),
      ),
    );
    final erased = await (widget.erase ?? _singleton.deleteAccount)();
    if (!mounted) return;
    _erasing = false;

    if (!erased) {
      navigator.pop();
      HapticUtils.error();
      showSettingsMessage(
        messenger,
        widget.isGuest
            ? 'Your records could not be erased. They are still on this '
                  'phone. Try again.'
            : 'Your account was not deleted, and your records are unchanged. '
                  'Check your connection and try again.',
        duration: const Duration(seconds: 8),
      );
      return;
    }

    HapticUtils.lightImpact();
    navigator.popUntil((route) => route.isFirst);
    if (!widget.isGuest && _singleton.accountDeletionWasPartial) {
      // The records are gone, but the sign-in identity remains until the
      // server removes it.
      showSettingsMessage(
        messenger,
        'Your health records were deleted. Our team will remove your sign-in '
        'record shortly.',
        duration: const Duration(seconds: 8),
      );
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    await widget.restart();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final guest = widget.isGuest;
    final action = guest ? 'Erase everything' : 'Delete my account';
    final holdings = [
      if (_singleton.log.isNotEmpty)
        counted(_singleton.log.length, 'symptom entry', 'symptom entries'),
      if (_singleton.schedule.isNotEmpty)
        '${counted(_singleton.schedule.length, 'medication')} and dose history',
      if (_singleton.recoverySessions.isNotEmpty)
        counted(_singleton.recoverySessions.length, 'practice session'),
      'Your profile and settings',
      if (!guest) 'Your sign-in and community posts',
    ];

    return AppPage(
      title: guest ? 'Erase this phone\'s records' : 'Delete account',
      dock: ListenableBuilder(
        listenable: _confirmation,
        builder: (context, _) {
          final confirmed = _confirmation.text.trim().toUpperCase() == 'DELETE';
          return FilledButton(
            onPressed: confirmed ? _erase : null,
            style: destructiveButtonStyle(context).copyWith(
              minimumSize: const WidgetStatePropertyAll(
                Size.fromHeight(AppSpace.control),
              ),
            ),
            child: Text(action, textAlign: TextAlign.center),
          );
        },
      ),
      body: SettingsScroll(
        children: [
          SettingsLead(
            title: guest
                ? 'This cannot be undone'
                : 'Delete your account for good?',
            body: guest
                ? 'ParkiWell has no other copy. These leave this phone:'
                : 'It cannot be undone. These leave your account and this '
                      'phone:',
          ),
          const SizedBox(height: 14),
          for (final holding in holdings)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: Text(
                holding,
                style: textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          const SizedBox(height: 24),
          Builder(
            builder: (context) => ModernButton(
              text: 'Save a copy first',
              isOutlined: true,
              onPressed: () => saveBackupFile(context),
            ),
          ),
          const SizedBox(height: AppSpace.section),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'To continue, type DELETE',
              style: textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _confirmation,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            style: textTheme.bodyLarge,
            decoration: const InputDecoration(
              hintText: 'DELETE',
              constraints: BoxConstraints(minHeight: AppSpace.control),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErasingDialog extends StatelessWidget {
  final bool isGuest;

  const _ErasingDialog({required this.isGuest});

  @override
  Widget build(BuildContext context) {
    // The page behind removes this route when the deletion ends, so the
    // back gesture must not remove it earlier.
    return PopScope(
      canPop: false,
      child: AlertDialog(
        scrollable: true,
        content: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 16),
              const CircularProgressIndicator(strokeWidth: 3),
              const SizedBox(height: 24),
              Text(
                isGuest ? 'Erasing your records' : 'Deleting your account',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
