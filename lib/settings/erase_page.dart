import 'dart:async';

import 'package:flutter/material.dart';
import 'package:terminate_restart/terminate_restart.dart';

import '../legal/legal_document.dart' show legalContactEmail;
import '../motion_coach/motion_session_history.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_modal.dart';
import '../widgets/app_page.dart';
import '../widgets/labeled_field.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'backup_file.dart';
import 'settings_widgets.dart';

Future<void> _restartApp() => TerminateRestart.instance.restartApp(
  options: const TerminateRestartOptions(terminate: false),
);

bool _mayHaveAccountRecords() => Singleton().mayHaveAccountRecords;

/// Deletes a member's account, or everything a guest stores on this device.
///
/// The page starts with the consequence and a backup file, and then names what is
/// deleted. The button comes last and stays off until the person types DELETE: an
/// unlocked phone or a tremor tap must never be enough to destroy a medical
/// history.
class ErasePage extends StatefulWidget {
  /// True when there is no account to delete: for a guest, and once the server
  /// said that the account is gone. The page then erases this device and nothing
  /// else, also if the account exists again by the time of the tap.
  final bool isGuest;

  /// Replaced in tests.
  final bool Function() mayHaveAccountRecords;
  final Future<bool> Function()? erase;
  final Future<void> Function() restart;

  const ErasePage({
    super.key,
    required this.isGuest,
    this.mayHaveAccountRecords = _mayHaveAccountRecords,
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
  int _motionResults = 0;

  @override
  void initState() {
    super.initState();
    _countMotionResults();
  }

  Future<void> _countMotionResults() async {
    final history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    if (mounted) setState(() => _motionResults = history.entries.length);
  }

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
      showAppDialog<void>(
        context: context,
        isDismissible: false,
        builder: (_) => _ErasingDialog(isGuest: widget.isGuest),
      ),
    );
    final erase =
        widget.erase ??
        (widget.isGuest ? _singleton.eraseDevice : _singleton.deleteAccount);
    final erased = await erase();
    if (!mounted) return;
    _erasing = false;

    if (!erased) {
      navigator.pop();
      HapticUtils.error();
      showAppMessageOn(
        messenger,
        widget.isGuest
            ? "Some of your data couldn't be erased from this device. Try "
                  'again.'
            : _singleton.isAccountDeletionUnconfirmed
            ? "ParkiWell couldn't confirm that your account was deleted. Your "
                  'records are still on this device. ParkiWell will check '
                  "again when you're online, and erase them once your account "
                  'is gone.'
            : !_singleton.hasFullAccount
            ? "Your account wasn't deleted, and your records are unchanged. "
                  'Sign in again, and then delete your account.'
            : "Your account wasn't deleted, and your records are unchanged. "
                  'Check your connection and try again.',
      );
      return;
    }

    HapticUtils.lightImpact();
    navigator.popUntil((route) => route.isFirst);
    if (!widget.isGuest && _singleton.accountDeletionWasPartial) {
      // The records are gone, but the sign-in identity remains until the
      // server removes it.
      showAppMessageOn(
        messenger,
        "Your health records were deleted, but your sign-in details weren't. "
        'Email us at $legalContactEmail to have them removed.',
      );
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    await widget.restart();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final guest = widget.isGuest;
    final action = guest ? 'Erase all data' : 'Delete account';
    final holdings = [
      if (_singleton.log.isNotEmpty)
        counted(_singleton.log.length, 'symptom entry', 'symptom entries'),
      if (_singleton.schedule.isNotEmpty)
        '${counted(_singleton.schedule.length, 'medication')} and dose history',
      if (_singleton.recoverySessions.isNotEmpty)
        counted(_singleton.recoverySessions.length, 'practice session'),
      if (_motionResults > 0) counted(_motionResults, 'Motion Coach result'),
      'Profile and settings',
      if (!guest) 'Sign-in details and community posts',
    ];

    // Leaves room for the button when the keyboard moves the field into view.
    final buttonRoom =
        AppSpace.tight +
        buttonTextScaler(context).scale(AppSpace.control) +
        AppSpace.s6;

    return AppPage(
      title: action,
      body: SettingsScroll(
        children: [
          StatusCard(
            title: 'This cannot be undone',
            tone: StatusTone.attention,
            lines: [
              if (!guest)
                'Your account and all your records will be permanently '
                    'deleted, both online and on this device.'
              else if (!widget.mayHaveAccountRecords())
                'All your records will be permanently erased from this device. '
                    'ParkiWell has no other copy of them.'
              else ...[
                'All your records will be permanently erased from this device.',
                "If you still have an account, its online records won't be "
                    'erased. To delete them, sign in, and then delete the '
                    'account in Profile, under Account.',
              ],
            ],
          ),
          const SizedBox(height: AppSpace.s4),
          if (_singleton.hasUnopenedRecords) ...[
            SettingsText(
              "Some earlier records or changes can't be opened right now. They "
              "won't be in a backup file, and "
              "${guest ? 'erasing your data' : 'deleting your account'} "
              'permanently deletes them too. To keep them, restart your device '
              'and open ParkiWell again first.',
            ),
            const SizedBox(height: AppSpace.s4),
          ],
          // The Builder gives the share sheet the button it belongs to.
          Builder(
            builder: (context) => ModernButton(
              text: 'Export a backup file first',
              prefersOneLine: true,
              onPressed: () => saveBackupFile(context),
            ),
          ),
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            header: guest ? 'What will be erased' : 'What will be deleted',
            children: [
              for (final holding in holdings) GroupedRow(title: holding),
            ],
          ),
          if (!guest) ...[
            const SizedBox(height: AppSpace.s4),
            const SettingsText(
              'If you signed in with Apple, also remove ParkiWell from your '
              'Apple Account. In iPhone Settings, open your name, then Sign '
              'in with Apple.',
            ),
          ],
          const SizedBox(height: AppSpace.section),
          LabeledField(
            label: 'Type DELETE to confirm',
            child: TextField(
              controller: _confirmation,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              scrollPadding: EdgeInsets.fromLTRB(20, 20, 20, buttonRoom),
              style: textTheme.bodyLarge,
              decoration: const InputDecoration(
                hintText: 'DELETE',
                constraints: BoxConstraints(minHeight: AppSpace.control),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.tight),
          ListenableBuilder(
            listenable: _confirmation,
            builder: (context, _) {
              final confirmed =
                  _confirmation.text.trim().toUpperCase() == 'DELETE';
              return FilledButton(
                onPressed: confirmed ? _erase : null,
                style: destructiveButtonStyle(context).copyWith(
                  minimumSize: const WidgetStatePropertyAll(
                    Size.fromHeight(AppSpace.control),
                  ),
                ),
                child: Text(
                  action,
                  textAlign: TextAlign.center,
                  textScaler: buttonTextScaler(context),
                ),
              );
            },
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
                isGuest ? 'Erasing your data…' : 'Deleting your account…',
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
