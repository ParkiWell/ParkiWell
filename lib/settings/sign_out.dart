import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../motion_coach/motion_coach_preferences.dart';
import '../motion_coach/motion_session_history.dart';
import '../services/medication_reminder_service.dart';
import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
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
  final losesResults =
      (!coaching.syncResultsEnabled && history.entries.isNotEmpty) ||
      account.resultsKeptHere > 0;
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
      'Some earlier records or changes on this device cannot be opened right '
          'now, and they may not be in your account. Signing out permanently '
          'deletes them. To keep them, restart your device and open ParkiWell '
          'again before you sign out.',
    if (isGone)
      'Your account no longer exists, so this device has the only copy of your '
          'records. Signing out permanently deletes them. To keep them, '
          'continue without an account.'
    else if (mayBeDeleted)
      'Your account may already be deleted. If it is, signing out permanently '
          'deletes the only copy of your records. To keep them, export a '
          'backup file first.'
    else if (unsaved > 0)
      'Signing out removes all records from this device. '
          '${one ? 'This change is' : 'These changes are'} not in your account '
          'and will be permanently lost.'
          '${canBackUp ? '' : ' To keep '
                    '${one ? 'it' : 'them'}, export a backup file first.'}'
    else
      'Signing out removes all records from this device. Records in your '
          'account will be available when you sign in again.',
    if (hasReminders)
      'Medication reminders will be turned off. Turn them on again after you '
          'sign in.',
    if (!coaching.syncResultsEnabled && history.entries.isNotEmpty)
      'Backup of Motion Coach results is off. Results that are not in your '
          'account will be permanently lost. To keep them, export a backup '
          'file first.'
    else if (account.resultsKeptHere > 0)
      '${counted(account.resultsKeptHere, 'Motion Coach result')} from before '
          'you signed in ${account.resultsKeptHere == 1 ? 'is' : 'are'} only '
          'on this device and will be permanently lost. To keep '
          '${account.resultsKeptHere == 1 ? 'it' : 'them'}, export a backup '
          'file first.',
    if (singleton.hasCommunityDrafts)
      'Your unfinished community posts and comments will be deleted.',
    if (hasUnsentBlocks)
      'Some members you blocked or unblocked are not updated in your account '
          'yet. If you sign out while offline, those changes will be lost.',
    'Your weekly goals, health priorities, and photo are stored only on this '
        'device, so you will need to set them up again. Custom symptoms that '
        'are not in an entry will be lost too. A backup file can restore your '
        'goals and custom symptoms.',
  ].join('\n\n');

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
        ? '${counted(unsaved, 'change')} ${one ? 'has' : 'have'} not been '
              'backed up'
        : 'Sign out?',
    message: message,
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
      // Refused changes go back in the queue, or the backup skips them.
      await singleton.retryDeadLetteredMutations();
      final done = await singleton.syncNow();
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
        'Your records stay on this device, and nothing more is backed up '
        'online.\n\n'
        'This does not delete an account that still exists. Its online '
        'records and community posts stay there, and you can delete them '
        'after you sign in again.\n\n'
        'If you sign in to an account later, the records on this device are '
        'added to that account.',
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
        ? 'You are using ParkiWell without an account. Your records are stored '
              'on this device.'
        : "Couldn't save your choice. Your records are unchanged. Try again.",
  );
}
