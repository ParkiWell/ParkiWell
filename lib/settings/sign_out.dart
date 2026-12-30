import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../motion_coach/motion_coach_preferences.dart';
import '../motion_coach/motion_session_history.dart';
import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/app_feedback.dart';
import 'account_snapshot.dart';

enum _SignOutChoice { backUp, signOut }

/// Confirms and signs a member out.
///
/// Signing out clears the records on this device, along with every change
/// that is not in the account yet, so those changes are named first.
Future<void> confirmSignOut(
  BuildContext context,
  AccountSnapshot account,
) async {
  final unsaved = account.waiting + account.refused;
  final one = unsaved == 1;
  // Exercise results exist only on this device while their backup is off.
  final coaching = MotionCoachPreferences.shared;
  if (!coaching.isLoaded) await coaching.load();
  final history = MotionSessionHistory.shared;
  if (!history.isLoaded) await history.load();
  if (!context.mounted) return;
  final losesResults =
      !coaching.syncResultsEnabled && history.entries.isNotEmpty;
  // Nothing is uploaded for someone who has not agreed to new documents.
  final canBackUp =
      unsaved > 0 &&
      LegalAcceptance.shared.allowsAccountStorage &&
      account.deletion != DeletionState.unconfirmed &&
      account.deletion != DeletionState.gone;
  final isGone = account.deletion == DeletionState.gone;
  final mayBeDeleted = account.deletion == DeletionState.unconfirmed;
  final message = [
    if (account.unopened)
      'Some earlier records or changes on this device cannot be opened right '
          'now, and they may not be in your account. Signing out permanently '
          'deletes them. To keep them, restart your device and open ParkiWell '
          'again before you sign out.',
    if (isGone)
      'Your account no longer exists. Signing out permanently deletes your '
          'records. To keep them, continue without an account in Backup and '
          'data.'
    else if (mayBeDeleted)
      'Your account may already be deleted. If it is, all records on this '
          'device will be permanently lost. To keep them, export a backup file '
          'first.',
    if (unsaved > 0)
      'Signing out removes all records from this device. '
          '${one ? 'This change is' : 'These changes are'} not in your account '
          'and will be permanently lost.'
          '${canBackUp ? '' : ' To keep '
                    '${one ? 'it' : 'them'}, export a backup file first.'}'
    else if (mayBeDeleted || isGone)
      'Signing out removes all records from this device.'
    else
      'Signing out removes all records from this device. Records in your '
          'account will be available when you sign in again.',
    'Your weekly goals, health priorities, added symptom names, and photo are '
        'stored only on this device. If you sign in again, you will need to '
        'set them up again.',
    if (losesResults)
      'Backup of Motion Coach results is off. Results that are not in your '
          'account will also be permanently lost.'
    else if (account.resultsKeptHere > 0)
      '${counted(account.resultsKeptHere, 'Motion Coach result')} from before '
          'you signed in ${account.resultsKeptHere == 1 ? 'is' : 'are'} only '
          'on this device and will also be permanently lost.',
  ].join('\n\n');

  final choice = await showChoiceDialog<_SignOutChoice>(
    context,
    title: unsaved > 0
        ? '${counted(unsaved, 'change')} ${one ? 'has' : 'have'} not been '
              'backed up'
        : 'Sign out?',
    message: message,
    primary: canBackUp
        ? const DialogChoice('Back up first', _SignOutChoice.backUp)
        : const DialogChoice('Sign out', _SignOutChoice.signOut),
    others: [
      if (canBackUp)
        const DialogChoice(
          'Sign out without backing up',
          _SignOutChoice.signOut,
          isDestructive: true,
        ),
    ],
  );
  if (choice == null || !context.mounted) return;
  HapticUtils.lightImpact();

  switch (choice) {
    case _SignOutChoice.backUp:
      final messenger = ScaffoldMessenger.of(context);
      // Refused changes go back in the queue, or the backup skips them.
      await Singleton().retryDeadLetteredMutations();
      final done = await Singleton().syncNow();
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
      await Singleton().signOut();
      // MyApp reacts to the cleared session and swaps the shell for setup,
      // so only the routes above the root need to go.
      navigator.popUntil((route) => route.isFirst);
  }
}
