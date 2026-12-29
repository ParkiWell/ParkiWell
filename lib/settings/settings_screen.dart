import 'dart:async';

import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_coach_preferences.dart';
import '../services/medication_reminder_service.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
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

/// The first page of Settings: the person, a short list of what they can
/// change with its current value, and the account actions.
class SettingsScreen extends StatefulWidget {
  /// Replaced in tests, which have no backend to sign in to.
  final AccountReader readAccount;

  const SettingsScreen({super.key, this.readAccount = readAccountSnapshot});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _singleton = Singleton();
  final _coaching = MotionCoachPreferences.shared;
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
    if (!_coaching.isLoaded) unawaited(_coaching.load());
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

  @override
  Widget build(BuildContext context) {
    final account = _account;
    final colors = context.colors;
    final realName = _realName;

    return AppPage(
      title: 'Settings',
      body: SettingsScroll(
        children: [
          AccountHeader(account: account),
          if (account.isGuest && account.accountsAvailable) ...[
            const SizedBox(height: 24),
            const AccountInvitation(),
          ],
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            children: [
              ValueRow(
                title: 'Appearance',
                value: _appearance.label,
                trailing: Container(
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
                title: 'Reminders',
                value: _reminderValue,
                onTap: () => _open(const RemindersPage()),
              ),
              if (motionCoachAvailable)
                ListenableBuilder(
                  listenable: _coaching,
                  builder: (context, _) => ValueRow(
                    title: 'Motion coach',
                    value: _coaching.speechEnabled ? 'Voice on' : 'Voice off',
                    onTap: () => _open(const CoachingPage()),
                  ),
                ),
              if (!account.isGuest)
                ValueRow(
                  title: 'Community privacy',
                  value: realName == null
                      ? null
                      : realName
                      ? 'Real name'
                      : 'Private name',
                  onTap: () => _open(const CommunityPrivacyPage()),
                ),
              ValueRow(
                title: 'Backup and data',
                // The header above already says where a guest's records are.
                value: account.isGuest
                    ? null
                    : describeBackup(account, DateTime.now()).short,
                onTap: () => _open(BackupPage(readAccount: widget.readAccount)),
              ),
              ValueRow(
                title: 'Help and about',
                onTap: () => _open(const HelpPage()),
              ),
            ],
          ),
          const SizedBox(height: 44),
          if (!account.isGuest) ...[
            CanvasRow(
              title: 'Sign out',
              chevron: false,
              onTap: () => confirmSignOut(context, account),
            ),
            Divider(color: colors.divider),
          ],
          CanvasRow(
            title: account.isGuest
                ? 'Erase everything on this phone'
                : 'Delete account',
            destructive: true,
            onTap: () => _open(ErasePage(isGuest: account.isGuest)),
          ),
        ],
      ),
    );
  }
}
