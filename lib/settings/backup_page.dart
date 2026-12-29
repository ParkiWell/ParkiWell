import 'package:flutter/material.dart';

import '../screens/account_screen.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import 'account_snapshot.dart';
import 'backup_file.dart';
import 'refused_changes_page.dart';
import 'restore_page.dart';
import 'settings_widgets.dart';

/// Backs up now, explains what is not backed up, and saves or restores a
/// copy of the records.
class BackupPage extends StatefulWidget {
  final AccountReader readAccount;

  const BackupPage({super.key, this.readAccount = readAccountSnapshot});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final _singleton = Singleton();
  late AccountSnapshot _account = widget.readAccount();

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
    final messenger = ScaffoldMessenger.of(context);
    final done = await _singleton.syncNow();
    if (!mounted) return;
    _onChange();
    if (done) {
      HapticUtils.success();
      return;
    }
    HapticUtils.error();
    showSettingsMessage(
      messenger,
      'The backup did not finish. Your records are safe on this phone.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
    final status = describeBackup(account, DateTime.now());
    final guest = account.isGuest;

    return AppPage(
      title: 'Backup and data',
      body: SettingsScroll(
        children: [
          SettingsLead(
            title: status.title,
            body: guest
                ? 'There is no other copy. If this phone is lost, your '
                      'records go with it.'
                : status.detail,
            live: true,
          ),
          if (account.refused > 0) ...[
            const SizedBox(height: 24),
            ModernButton(
              text: 'See what is missing',
              onPressed: () =>
                  openSettingsPage<void>(context, const RefusedChangesPage()),
            ),
          ],
          if (!guest) ...[
            SizedBox(height: account.refused > 0 ? 12 : 24),
            if (account.signedIn)
              ModernButton(
                text: 'Back up now',
                isOutlined: account.refused > 0,
                isLoading: account.syncing,
                onPressed: _backUpNow,
              )
            else
              ModernButton(
                text: 'Sign in again',
                isOutlined: account.refused > 0,
                onPressed: () => openSettingsPage<bool>(
                  context,
                  const AccountScreen(startInSignIn: true),
                ),
              ),
          ],
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            header: 'Your own copy',
            footer: account.olderHistoryHidden
                ? 'This phone shows your most recent records. Your account '
                      'holds the full history, so a copy saved here has only '
                      'the recent part.'
                : null,
            children: [
              // The Builder gives the share sheet the row it belongs to.
              Builder(
                builder: (context) => ValueRow(
                  title: 'Save a copy',
                  onTap: () => saveBackupFile(context),
                ),
              ),
              ValueRow(
                title: 'Restore from a copy',
                onTap: () =>
                    openSettingsPage<void>(context, const RestorePage()),
              ),
            ],
          ),
          if (guest && account.accountsAvailable) ...[
            const SizedBox(height: 20),
            CanvasRow(
              title: 'Back up with an account',
              subtitle: 'Your records upload once you sign up',
              onTap: () =>
                  openSettingsPage<bool>(context, const AccountScreen()),
            ),
          ],
        ],
      ),
    );
  }
}
