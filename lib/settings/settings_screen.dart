import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../services/medication_reminder_service.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'account_header.dart';
import 'account_snapshot.dart';
import 'appearance_page.dart';
import 'backup_page.dart';
import 'coaching_page.dart';
import 'community_privacy_page.dart';
import 'erase_page.dart';
import 'help_page.dart';
import 'reminders_page.dart';
import 'settings_widgets.dart';
import 'sign_out.dart';
import 'theme_preview.dart';

/// The first page of Settings: the person, a backup that needs attention, a
/// short list of what they can change, and the account actions.
class SettingsScreen extends StatefulWidget {
  /// Replaced in tests, which have no backend to sign in to.
  final AccountReader readAccount;

  const SettingsScreen({super.key, this.readAccount = readAccountSnapshot});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _singleton = Singleton();
  final _reminders = MedicationReminderService();

  late AccountSnapshot _account = widget.readAccount();
  late String _image = _singleton.image;
  late AppearanceChoice _appearance = currentAppearance();
  String? _reminderValue;
  bool? _realName;

  @override
  void initState() {
    super.initState();
    _singleton.addListener(_onChange);
    _loadValues();
  }

  @override
  void dispose() {
    _singleton.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    final account = widget.readAccount();
    final image = _singleton.image;
    final appearance = currentAppearance();
    if (account == _account && image == _image && appearance == _appearance) {
      return;
    }
    setState(() {
      _account = account;
      _image = image;
      _appearance = appearance;
    });
  }

  /// Reads the values that are stored outside the singleton.
  Future<void> _loadValues() async {
    final enabled = await _reminders.remindersEnabled();
    final realName = await _singleton.getCommunityUseRealName();
    if (!mounted) return;
    setState(() {
      _reminderValue = describeReminders(enabled: enabled, allowed: true);
      _realName = realName;
    });
    if (!enabled) return;
    final allowed = await notificationsAllowed();
    if (!mounted || allowed) return;
    setState(() {
      _reminderValue = describeReminders(enabled: true, allowed: false);
    });
  }

  Future<void> _open(Widget page) async {
    await openSettingsPage<void>(context, page);
    if (mounted) await _loadValues();
  }

  void _openBackup() => _open(BackupPage(readAccount: widget.readAccount));

  @override
  Widget build(BuildContext context) {
    final account = _account;
    final colors = context.colors;
    final realName = _realName;
    final backup = describeBackup(account, DateTime.now());
    final invites = account.isGuest && account.accountsAvailable;
    final needsAttention = backup.state == BackupState.attention;

    return AppPage(
      title: 'Settings',
      body: SettingsScroll(
        children: [
          AccountHeader(account: account),
          if (invites) ...[
            const SizedBox(height: AppSpace.s6),
            const AccountInvitation(),
          ] else if (needsAttention) ...[
            const SizedBox(height: AppSpace.s6),
            StatusCard(
              title: backup.title,
              lines: [backup.detail],
              tone: StatusTone.attention,
              isLive: true,
              actions: [
                ModernButton(
                  text: 'View backup options',
                  isOutlined: true,
                  onPressed: _openBackup,
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            header: 'Preferences',
            children: [
              ValueRow(
                title: 'Appearance',
                value: _appearance.label,
                // Large text needs the width of the picture.
                trailing: usesLargeText(context)
                    ? null
                    : Container(
                        width: 32,
                        height: 44,
                        foregroundDecoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: colors.border.withValues(alpha: 0.6),
                          ),
                        ),
                        child: ThemePreview(choice: _appearance, radius: 8),
                      ),
                onTap: () => _open(const AppearancePage()),
              ),
              ValueRow(
                title: 'Medication reminders',
                value: _reminderValue,
                onTap: () => _open(const RemindersPage()),
              ),
              if (motionCoachAvailable)
                ValueRow(
                  title: 'Motion Coach',
                  onTap: () => _open(const CoachingPage()),
                ),
              if (!account.isGuest)
                ValueRow(
                  title: 'Community privacy',
                  value: realName == null
                      ? null
                      : realName
                      ? 'Real name'
                      : 'Alias',
                  onTap: () => _open(const CommunityPrivacyPage()),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            header: 'Data and support',
            children: [
              ValueRow(
                title: 'Backup and data',
                // A card above already gives the state in these two cases.
                value: invites || needsAttention ? null : backup.short,
                onTap: _openBackup,
              ),
              ValueRow(
                title: 'Help and about',
                onTap: () => _open(const HelpPage()),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.section),
          if (!account.isGuest) ...[
            GroupedSection(
              children: [
                _ActionRow(
                  title: 'Sign out',
                  onTap: () => confirmSignOut(context, account),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s6),
          ],
          GroupedSection(
            children: [
              _ActionRow(
                title: account.isGuest ? 'Erase all data' : 'Delete account',
                isDestructive: true,
                onTap: () => _open(ErasePage(isGuest: account.isGuest)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A row that starts an action of the account.
class _ActionRow extends StatelessWidget {
  final String title;
  final bool isDestructive;
  final VoidCallback onTap;

  const _ActionRow({
    required this.title,
    required this.onTap,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: GroupedRow(
        title: title,
        destructive: isDestructive,
        chevron: false,
        onTap: () {
          HapticUtils.lightImpact();
          onTap();
        },
      ),
    ),
  );
}
