import 'package:flutter/material.dart';

import '../Manage/record_summary.dart';
import '../legal/legal_document.dart' show legalContactEmail;
import '../screens/account_screen.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'account_snapshot.dart';
import 'backup_file.dart';
import 'left_behind_notice.dart';
import 'refused_changes_page.dart';
import 'restore_page.dart';
import 'settings_widgets.dart';

/// The state of the backup with the action it calls for, and backup files the
/// person keeps on their own.
class BackupPage extends StatefulWidget {
  final AccountReader readAccount;

  const BackupPage({super.key, this.readAccount = readAccountSnapshot});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final _singleton = Singleton();
  late AccountSnapshot _account = widget.readAccount();

  /// True after a backup started here did not finish.
  bool _lastAttemptFailed = false;

  /// True while the account is being deleted.
  bool _stopping = false;

  @override
  void initState() {
    super.initState();
    _singleton.addListener(_onChange);
  }

  @override
  void dispose() {
    _singleton.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    final next = widget.readAccount();
    if (!mounted || next == _account) return;
    setState(() {
      // A backup that finished in the background settles an earlier failure.
      if (next.lastBackup != _account.lastBackup) _lastAttemptFailed = false;
      _account = next;
    });
  }

  Future<void> _backUpNow() async {
    var done = false;
    try {
      // Refused changes go back in the queue, or the backup skips them.
      if (_account.refused > 0) await _singleton.retryDeadLetteredMutations();
      done = await _singleton.syncNow();
    } catch (_) {
      // The queue could not be written, and is what it was before.
    }
    if (!mounted) return;
    done ? HapticUtils.success() : HapticUtils.error();
    // The status card announces the result.
    setState(() {
      _lastAttemptFailed = !done;
      _account = widget.readAccount();
    });
  }

  /// Keeps the records here and stops using the account.
  Future<void> _leaveAccount() async {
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
    if (confirmed != true || !mounted) return;
    final done = await _singleton.continueWithoutAccount();
    if (!mounted) return;
    done ? HapticUtils.success() : HapticUtils.error();
    setState(() => _account = widget.readAccount());
    showAppMessageOn(
      messenger,
      done
          ? 'You are using ParkiWell without an account. Your records are '
                'stored on this device.'
          : "Couldn't save your choice. Your records are unchanged. Try again.",
    );
  }

  /// Ends the consent to store health data in an account.
  Future<void> _stopOnlineStorage() async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showChoiceDialog<bool>(
      context,
      title: 'Stop storing health data online?',
      message:
          'This withdraws your consent. Your account, its online records, and '
          'your community posts will be permanently deleted.\n\n'
          'Your records on this device are kept, including your Motion Coach '
          'results, and you can keep using ParkiWell without an account. '
          'ParkiWell first copies the records in your account to this device, '
          'and deletes nothing if that fails.',
      primary: const DialogChoice('Delete account and keep records', true),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _stopping = true);
    final done = await _singleton.stopOnlineStorage();
    if (!mounted) return;
    done ? HapticUtils.success() : HapticUtils.error();
    setState(() {
      _stopping = false;
      _account = widget.readAccount();
    });
    showAppMessageOn(
      messenger,
      !done && _singleton.accountCopyFailed
          ? "Your records couldn't all be copied to this device, so nothing "
                'was deleted. Check your connection and try again.'
          : !done && _singleton.isAccountDeletionUnconfirmed
          ? "ParkiWell couldn't confirm that your account was deleted. Your "
                'records are still stored on this device. ParkiWell will check '
                "again when you're connected to the internet."
          : !done
          ? 'Your account was not deleted. Check your connection and try '
                'again.'
          : _singleton.accountDeletionWasPartial
          ? 'Your online records were deleted, but your sign-in record was '
                'not. Email us at $legalContactEmail to have it removed.'
          : 'Your account was deleted. Your records are stored on this device.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
    final status = describeBackup(
      account,
      DateTime.now(),
      lastAttemptFailed: _lastAttemptFailed,
    );
    final guest = account.isGuest;

    return AppPage(
      title: 'Backup and data',
      body: SettingsScroll(
        children: [
          const LeftBehindNotice(),
          StatusCard(
            title: status.title,
            lines: [status.detail],
            isLive: true,
            tone: switch (status.state) {
              BackupState.attention => StatusTone.attention,
              BackupState.upToDate => StatusTone.done,
              _ => StatusTone.neutral,
            },
            icon: switch (status.state) {
              BackupState.onThisDevice => AppIcons.phone,
              BackupState.working => AppIcons.refresh,
              BackupState.waiting => AppIcons.clock,
              _ => null,
            },
            actions: [
              if (guest) ...[
                if (account.accountsAvailable)
                  ModernButton(
                    text: 'Create an account',
                    onPressed: () =>
                        openSettingsPage<bool>(context, const AccountScreen()),
                  ),
              ] else if (account.deletion == DeletionState.gone)
                ModernButton(
                  text: 'Continue without an account',
                  onPressed: _leaveAccount,
                )
              else if (account.signedIn)
                ModernButton(
                  text:
                      account.unopened ||
                          account.deletion == DeletionState.unconfirmed
                      ? 'Check again'
                      : 'Back up now',
                  isOutlined: status.state == BackupState.upToDate,
                  isLoading: account.syncing,
                  onPressed: _backUpNow,
                )
              else
                ModernButton(
                  text: 'Sign in again',
                  onPressed: () => openSettingsPage<bool>(
                    context,
                    const AccountScreen(startInSignIn: true),
                  ),
                ),
              if (account.mayLeaveAccount &&
                  account.deletion != DeletionState.gone)
                TextActionButton(
                  text: 'Continue without an account',
                  onPressed: _leaveAccount,
                ),
              if (account.refused > 0)
                TextActionButton(
                  text: 'View backup details',
                  onPressed: () => openSettingsPage<void>(
                    context,
                    const RefusedChangesPage(),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            header: 'Backup files',
            footer: account.olderHistoryHidden
                ? 'Some Motion Coach results in your account are not on this '
                      'device, so a file exported here does not contain them.'
                : null,
            children: [
              // The Builder gives the share sheet the row it belongs to.
              Builder(
                builder: (context) => ValueRow(
                  title: 'Export a backup file',
                  onTap: () => saveBackupFile(context),
                ),
              ),
              ValueRow(
                title: 'Restore from a backup file',
                onTap: () =>
                    openSettingsPage<void>(context, const RestorePage()),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            header: 'Health summary',
            children: [
              ValueRow(
                title: 'Share a summary',
                subtitle: 'A text summary for you or your care team.',
                onTap: () => openSettingsPage<void>(
                  context,
                  const RecordSummaryScreen(),
                ),
              ),
            ],
          ),
          if (account.signedIn && account.deletion != DeletionState.gone) ...[
            const SizedBox(height: AppSpace.section),
            GroupedSection(
              header: 'Consent',
              children: [
                ValueRow(
                  title: 'Stop storing health data online',
                  subtitle: _stopping
                      ? 'Deleting your account…'
                      : 'Delete your account and keep your records on this '
                            'device.',
                  onTap: _stopping ? () {} : _stopOnlineStorage,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
