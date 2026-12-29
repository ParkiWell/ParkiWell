import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'account_snapshot.dart';
import 'backup_file.dart';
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
    if (mounted && next != _account) setState(() => _account = next);
  }

  Future<void> _backUpNow() async {
    // Refused changes go back in the queue, or the backup skips them.
    if (_account.refused > 0) await _singleton.retryDeadLetteredMutations();
    final done = await _singleton.syncNow();
    if (!mounted) return;
    done ? HapticUtils.success() : HapticUtils.error();
    // The status card announces the result.
    setState(() {
      _lastAttemptFailed = !done;
      _account = widget.readAccount();
    });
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
              ] else if (account.signedIn)
                ModernButton(
                  text: 'Back up now',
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
                ? 'This device shows your most recent records. Your full '
                      'history is in your account, so a file exported here '
                      'contains only the recent records.'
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
        ],
      ),
    );
  }
}
