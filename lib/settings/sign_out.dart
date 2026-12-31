import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../motion_coach/motion_coach_preferences.dart';
import '../motion_coach/motion_session_history.dart';
import '../services/custom_symptoms.dart';
import '../services/medication_reminder_service.dart';
import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart' show WholeWordText;
import '../widgets/app_feedback.dart';
import 'account_snapshot.dart';
import 'backup_file.dart';

enum _SignOutChoice { backUp, leaveAccount, export, stay, signOut }

/// Confirms and signs a member out.
///
/// Signing out clears the records on this device, along with everything that is
/// not in the account. The dialog names what would be lost. When that includes
/// the only copy of a record, the first answer is the way to keep it, and the
/// answer that signs out says what it deletes.
Future<void> confirmSignOut(
  BuildContext context,
  AccountSnapshot account,
) async {
  final singleton = Singleton();
  final unsaved = account.waiting + account.refused;
  final one = unsaved == 1;
  // Exercise results exist only on this device while their backup is off.
  final coaching = MotionCoachPreferences.shared;
  if (!coaching.isLoaded) await coaching.load();
  final history = MotionSessionHistory.shared;
  if (!history.isLoaded) await history.load();
  final hasReminders = await MedicationReminderService().remindersEnabled();
  final hasUnsentBlocks = await singleton.hasUnsentBlocks();
  if (!context.mounted) return;
  final hasUnsavedResults =
      !coaching.syncResultsEnabled && history.entries.isNotEmpty;
  final losesResults = hasUnsavedResults || account.resultsKeptHere > 0;
  final isGone = account.deletion == DeletionState.gone;
  final mayBeDeleted = account.deletion == DeletionState.unconfirmed;
  // Nothing is uploaded for someone who has not agreed to new documents.
  final canBackUp =
      unsaved > 0 &&
      LegalAcceptance.shared.allowsAccountStorage &&
      !mayBeDeleted &&
      !isGone;

  final message = [
    if (account.unopened)
      "Some earlier records or changes on this device can't be opened right "
          'now, and they may not be in your account. Signing out permanently '
          'deletes them. To keep them, restart your device and open ParkiWell '
          'again before you sign out.',
    if (isGone)
      'Your account is no longer available, so this device has the only copy '
          'of your records. Signing out permanently deletes them. To keep '
          'them, continue without an account.'
    else if (mayBeDeleted)
      'Your account may already be deleted. If it is, signing out permanently '
          'deletes the only copy of your records. To keep them, export a '
          'backup file first.'
    else if (unsaved > 0)
      'Signing out removes all records from this device. '
          "${one ? "This change isn't" : "These changes aren't"} in your "
          'account and will be permanently lost.'
          '${canBackUp ? '' : ' To keep '
                    '${one ? 'it' : 'them'}, export a backup file first.'}'
    else
      "Signing out removes all records from this device. You'll see the "
          'records in your account again when you sign back in.',
  ].join('\n\n');

  final hasCustomSymptoms = CustomSymptomStore.shared.names.isNotEmpty;
  final lost = [
    if (isGone)
      'All records on this device'
    else if (unsaved > 0)
      "${counted(unsaved, 'change')} that ${one ? "isn't" : "aren't"} backed up",
    if (hasUnsavedResults)
      "Motion Coach results that aren't in your account, because their backup "
          'is off'
    else if (account.resultsKeptHere > 0)
      '${counted(account.resultsKeptHere, 'Motion Coach result')} from before '
          'you signed in',
    if (singleton.hasCommunityDrafts)
      'Your unfinished community posts and comments',
    if (hasUnsentBlocks)
      "Recent changes to your blocked members, if you're offline when you sign "
          'out',
    if (hasCustomSymptoms) "Custom symptoms you haven't used in an entry",
  ];
  final restorable = [
    if (isGone) 'records',
    if (losesResults) 'Motion Coach results',
    'weekly goals',
    if (hasCustomSymptoms) 'custom symptoms',
  ];
  final details = [
    if (lost.isNotEmpty) DialogList("You'll permanently lose:", lost),
    DialogList("You'll need to set up again:", [
      if (hasReminders) 'Medication reminders, which will be turned off',
      'Weekly goals',
      'Home screen order',
      'Profile photo',
    ]),
    WholeWordText(
      losesResults
          ? 'To keep your ${joinWords(restorable)}, export a backup file first.'
          : 'A backup file can restore your ${joinWords(restorable)}.',
    ),
  ];

  const export = DialogChoice('Export a backup file', _SignOutChoice.export);
  final keep = isGone
      ? const DialogChoice(
          'Continue without an account',
          _SignOutChoice.leaveAccount,
        )
      : account.unopened
      ? const DialogChoice('Stay signed in', _SignOutChoice.stay)
      : mayBeDeleted
      ? export
      : canBackUp
      ? const DialogChoice('Back up first', _SignOutChoice.backUp)
      : unsaved > 0 || losesResults
      ? export
      : null;
  final choice = await showChoiceDialog<_SignOutChoice>(
    context,
    title: unsaved > 0 && !isGone
        ? "${counted(unsaved, 'change')} ${one ? "hasn't" : "haven't"} been "
              'backed up'
        : 'Sign out?',
    message: message,
    details: details,
    primary: keep ?? const DialogChoice('Sign out', _SignOutChoice.signOut),
    others: [
      if (keep != null)
        DialogChoice(
          isGone || mayBeDeleted || account.unopened
              ? 'Sign out and delete records'
              : unsaved > 0
              ? 'Sign out without backing up'
              : 'Sign out and delete results',
          _SignOutChoice.signOut,
          isDestructive: true,
        ),
    ],
    cancelLabel: keep?.value == _SignOutChoice.stay ? null : 'Cancel',
  );
  if (choice == null || !context.mounted) return;
  HapticUtils.lightImpact();

  switch (choice) {
    case _SignOutChoice.stay:
      break;
    case _SignOutChoice.export:
      await saveBackupFile(context);
    case _SignOutChoice.leaveAccount:
      await leaveAccount(ScaffoldMessenger.of(context));
    case _SignOutChoice.backUp:
      final messenger = ScaffoldMessenger.of(context);
      final done = await singleton.backUpNow();
      done ? HapticUtils.success() : HapticUtils.error();
      showAppMessageOn(
        messenger,
        done
            ? 'Backup complete. You can sign out now.'
            : "Couldn't complete the backup, so you're still signed in. Check "
                  'your connection and try again.',
      );
    case _SignOutChoice.signOut:
      final navigator = Navigator.of(context);
      await singleton.signOut();
      // MyApp reacts to the cleared session and swaps the shell for setup,
      // so only the routes above the root need to go.
      navigator.popUntil((route) => route.isFirst);
  }
}

/// Asks before the person keeps the records here and stops using the account.
Future<void> confirmLeaveAccount(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await showChoiceDialog<bool>(
    context,
    title: 'Continue without an account?',
    message:
        'Your records will stay on this device, and nothing more will be '
        'backed up online.\n\n'
        "If your account still exists, this won't delete it. Its online "
        'records and community posts will stay there until you sign in again '
        'and delete them.\n\n'
        'If you sign in later, the records on this device will be added to '
        'that account.',
    primary: const DialogChoice('Continue without an account', true),
  );
  if (confirmed == true) await leaveAccount(messenger);
}

/// Goes on without the account and keeps the records here, and says how that
/// ended.
Future<void> leaveAccount(ScaffoldMessengerState messenger) async {
  final done = await Singleton().continueWithoutAccount();
  done ? HapticUtils.success() : HapticUtils.error();
  showAppMessageOn(
    messenger,
    done
        ? "You're using ParkiWell without an account. Your records are stored "
              'on this device.'
        : "Couldn't save your choice. Your records are unchanged. Try again.",
  );
}
