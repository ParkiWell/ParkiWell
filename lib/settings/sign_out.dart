import 'package:flutter/material.dart';

import '../singleton.dart';
import '../utils/haptic_utils.dart';
import 'account_snapshot.dart';
import 'friendly_dates.dart';
import 'settings_widgets.dart';

enum _SignOutChoice { backUp, signOut }

/// Confirms and signs a member out.
///
/// Signing out clears the records on this phone, along with every change
/// that is not in the account yet, so those changes are named first.
Future<void> confirmSignOut(
  BuildContext context,
  AccountSnapshot account,
) async {
  final unsaved = account.waiting + account.refused;
  final choice = await showDialog<_SignOutChoice>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: 8,
      title: Text(
        unsaved > 0
            ? '${counted(unsaved, 'change')} '
                  '${unsaved == 1 ? 'is' : 'are'} not backed up'
            : 'Sign out?',
      ),
      content: Text(
        unsaved > 0
            ? 'If you sign out now, ${unsaved == 1 ? 'it is' : 'they are'} '
                  'lost for good.'
            : 'Your records stay in your account. Sign in again to see them '
                  'on this phone.',
      ),
      actions: unsaved > 0
          ? [
              // Three answers of different length do not fit in one row.
              SizedBox(
                width: double.maxFinite,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      onPressed: () => Navigator.pop(c, _SignOutChoice.backUp),
                      child: const Text('Back up first'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => Navigator.pop(c, _SignOutChoice.signOut),
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(c).colorScheme.error,
                      ),
                      child: const Text('Sign out anyway'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, _SignOutChoice.signOut),
                child: const Text('Sign out'),
              ),
            ],
    ),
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
      showSettingsMessage(
        messenger,
        done
            ? 'Everything is backed up. You can sign out now.'
            : 'The backup did not finish, so you are still signed in.',
      );
    case _SignOutChoice.signOut:
      final navigator = Navigator.of(context);
      await Singleton().signOut();
      // MyApp reacts to the cleared session and swaps the shell for setup,
      // so only the routes above the root need to go.
      navigator.popUntil((route) => route.isFirst);
  }
}
