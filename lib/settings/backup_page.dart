import 'package:flutter/material.dart';

import '../legal/legal_consent.dart' show AccountConsentForm;
import '../legal/legal_document.dart' show legalContactEmail;
import '../legal/legal_update_screen.dart' show agreeToAccountStorage;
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
import 'sign_out.dart' show leaveAccount;

/// Where the records are, the action that keeps them, and the backup files a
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

  /// Asks for the consent that the backup waits for, and then backs up.
  Future<void> _turnOnBackup() async {
    final agreed = await openSettingsPage<bool>(
      context,
      Builder(
        builder: (page) => AppPage(
          title: 'Online backup',
          body: SettingsScroll(
            children: [
              AccountConsentForm(
                isMember: true,
                onAgreed: () => Navigator.pop(page, true),
              ),
            ],
          ),
        ),
      ),
    );
    if (agreed != true) return;
    await agreeToAccountStorage();
    if (mounted) await _backUpNow();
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
    await leaveAccount(messenger);
    if (mounted) setState(() => _account = widget.readAccount());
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
          ? 'Your online records were deleted, but your sign-in details were '
                'not. Email us at $legalContactEmail to have them removed.'
          : 'Your account was deleted. Your records are stored on this device.',
    );
  }

  /// What the person can do about [status], the main answer first. When records
  /// exist only here, that is the way to keep them.
  List<Widget> _actions(BackupStatus status) {
    final account = _account;
    ModernButton button(
      String text,
      VoidCallback onPressed, {
      bool isOutlined = false,
      bool isLoading = false,
    }) => ModernButton(
      text: text,
      onPressed: onPressed,
      isOutlined: isOutlined,
      isLoading: isLoading,
    );
    final backUp = button(
      account.unopened || account.deletion == DeletionState.unconfirmed
          ? 'Check again'
          : status.state == BackupState.attention
          ? 'Try again'
          : 'Back up now',
      _backUpNow,
      // Neither has anything for the person to do now.
      isOutlined: status.state == BackupState.upToDate || !account.online,
      isLoading: account.syncing,
    );
    // The Builder gives the share sheet the button it belongs to.
    Widget export({bool isOutlined = false}) => Builder(
      builder: (context) => button(
        'Export a backup file',
        () => saveBackupFile(context),
        isOutlined: isOutlined,
      ),
    );
    return [
      if (account.saveFailed)
        export()
      else if (account.isGuest) ...[
        // An account does not help with records that can't be opened.
        if (account.accountsAvailable && !account.unopened)
          button(
            'Create an account',
            () => openSettingsPage<bool>(context, const AccountScreen()),
          ),
        export(isOutlined: account.accountsAvailable || account.unopened),
      ] else if (account.deletion == DeletionState.gone)
        button('Continue without an account', _leaveAccount)
      else if (!account.signedIn)
        button(
          'Sign in again',
          () => openSettingsPage<bool>(
            context,
            const AccountScreen(startInSignIn: true),
          ),
        )
      else if (!account.storageAllowed)
        button('Turn on online backup', _turnOnBackup)
      else
        backUp,
      if (account.mayLeaveAccount && account.deletion != DeletionState.gone)
        TextActionButton(
          text: 'Continue without an account',
          onPressed: _leaveAccount,
        ),
      if (account.refused > 0)
        TextActionButton(
          text: 'View backup details',
          onPressed: () =>
              openSettingsPage<void>(context, const RefusedChangesPage()),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
    final status = describeBackup(
      account,
      DateTime.now(),
      is24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
      lastAttemptFailed: _lastAttemptFailed,
    );

    return AppPage(
      title: 'Backup and data',
      body: SettingsScroll(
        children: [
          const LeftBehindNotice(),
          StatusCard(
            title: status.title,
            lines: [...status.detail.split('\n'), ?status.checked],
            isLive: true,
            leadsWithActions: true,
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
            actions: _actions(status),
          ),
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            header: 'Backup files',
            footer: account.olderHistoryHidden
                ? 'Some Motion Coach results in your account are not on this '
                      'device, so a file exported here does not contain them.'
                : null,
            children: [
              // The card above already offers it when it is the way to keep the
              // records.
              if (!account.isGuest && !account.saveFailed)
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
