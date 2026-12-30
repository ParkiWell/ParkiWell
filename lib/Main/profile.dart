import 'package:flutter/material.dart';

import '../Manage/record_summary.dart';
import '../Recovery/goal_editor_sheet.dart';
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_coach_preferences.dart';
import '../profile/care_focus_view.dart';
import '../profile/profile_sections.dart';
import '../services/auth_message.dart';
import '../services/care_focus.dart';
import '../services/cloud_backend_service.dart';
import '../services/medication_reminder_service.dart';
import '../settings/account_page.dart';
import '../settings/account_snapshot.dart';
import '../settings/appearance_page.dart';
import '../settings/backup_page.dart';
import '../settings/coaching_page.dart';
import '../settings/community_privacy_page.dart';
import '../settings/erase_page.dart';
import '../settings/help_page.dart';
import '../settings/reminders_page.dart';
import '../settings/settings_widgets.dart';
import '../settings/theme_preview.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/edit_profile_sheet.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import '../widgets/updates_while_shown.dart';

/// Everything on this tab that the stores in memory know. An equal value means
/// a notification changed nothing here.
typedef _Shown = ({
  AccountSnapshot account,
  String image,
  AppearanceChoice appearance,
  String priorities,
  int movementGoal,
  int speechGoal,
  bool speaks,
});

/// The person, their preferences, and their data. Each row shows its present
/// value and opens the page that changes it.
class ProfileScreen extends StatefulWidget {
  /// Replaced in tests, which have no backend to sign in to.
  final AccountReader readAccount;

  const ProfileScreen({super.key, this.readAccount = readAccountSnapshot});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with UpdatesWhileShown {
  final _singleton = Singleton();
  final _reminders = MedicationReminderService();
  final _coaching = MotionCoachPreferences.shared;
  late final Listenable _stores = Listenable.merge([
    _singleton,
    _coaching,
    CareFocusStore.shared,
  ]);
  late final AppLifecycleListener _lifecycle;
  late _Shown _shown = _read();

  // These are stored outside the memory of the app, and are read again when the
  // person comes back to this tab.
  bool _isOnTab = false;
  String? _reminderValue;
  bool? _realName;
  bool? _emailConfirmed;
  bool _isSendingEmail = false;

  _Shown _read() => (
    account: widget.readAccount(),
    image: _singleton.image,
    appearance: currentAppearance(),
    priorities: describePriorities(CareFocusStore.shared.priorities),
    movementGoal: _singleton.weeklyPhysicalExerciseGoal,
    speechGoal: _singleton.weeklySpeechExerciseGoal,
    speaks: _coaching.speechEnabled,
  );

  @override
  void initState() {
    super.initState();
    _isOnTab = _singleton.page == AppTab.profile;
    _stores.addListener(_onChange);
    // Notifications can be turned off in the device settings meanwhile.
    _lifecycle = AppLifecycleListener(onResume: _loadValues);
    if (!_coaching.isLoaded) _coaching.load();
    _loadValues();
    _checkEmail();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _stores.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    final isOnTab = _singleton.page == AppTab.profile;
    if (isOnTab && !_isOnTab) _loadValues();
    _isOnTab = isOnTab;

    final before = _shown.account;
    final next = _read();
    if (next == _shown) return;
    updateWhenShown();
    if (next.account.isGuest != before.isGuest ||
        next.account.signedIn != before.signedIn) {
      _checkEmail();
    }
  }

  @override
  void applyUpdate() => _shown = _read();

  Future<void> _loadValues() async {
    final enabled = await _reminders.remindersEnabled();
    final realName = await _singleton.getCommunityUseRealName();
    if (!mounted) return;
    void show(String? reminders) {
      if (reminders == _reminderValue && realName == _realName) return;
      _reminderValue = reminders;
      _realName = realName;
      updateWhenShown();
    }

    // The device answers through a plugin, which can take longer. The value from
    // before stays until then.
    if (!enabled || _reminderValue == null) {
      show(describeReminders(enabled: enabled, allowed: true));
    } else {
      show(_reminderValue);
    }
    if (!enabled) return;
    final allowed = await notificationsAllowed();
    if (mounted) show(describeReminders(enabled: true, allowed: allowed));
  }

  Future<void> _checkEmail() async {
    final confirmed = await _singleton.isCurrentUserEmailVerified();
    if (!mounted || confirmed == _emailConfirmed) return;
    _emailConfirmed = confirmed;
    updateWhenShown();
  }

  Future<void> _sendEmailAgain() async {
    if (_isSendingEmail) return;
    _isSendingEmail = true;
    final messenger = ScaffoldMessenger.of(context);
    final sent = await _singleton.resendEmailVerification(
      _singleton.email.trim(),
    );
    final failure = AuthMessage.emailNotSent(
      CloudBackendService().lastAuthFailure,
    );
    _isSendingEmail = false;
    sent ? HapticUtils.success() : HapticUtils.error();
    showAppMessageOn(
      messenger,
      sent
          ? 'Confirmation email sent. Open the link to confirm your email '
                'address.'
          : '${failure.title}. ${failure.detail}',
    );
  }

  Future<void> _changeGoals() => showGoalEditorSheet(
    context,
    speechGoal: _singleton.weeklySpeechExerciseGoal,
    movementGoal: _singleton.weeklyPhysicalExerciseGoal,
    onSave: (speech, movement) => _singleton.setTherapyGoals(
      weeklySpeech: speech,
      weeklyPhysical: movement,
    ),
  );

  Future<void> _open(Widget page) async {
    await openSettingsPage<void>(context, page);
    if (mounted) await _loadValues();
  }

  void _openBackup() => _open(BackupPage(readAccount: widget.readAccount));

  /// The records or the account need the person now.
  Widget? _notice(BackupStatus backup) {
    final account = _shown.account;
    if (backup.state == BackupState.attention) {
      return StatusCard(
        title: backup.title,
        lines: backup.detail.split('\n'),
        tone: StatusTone.attention,
        isLive: true,
        leadsWithActions: true,
        actions: [
          ModernButton(
            text: 'View options',
            isOutlined: true,
            onPressed: _openBackup,
          ),
        ],
      );
    }
    if (account.isGuest && account.accountsAvailable) {
      return const AccountInvitation();
    }
    final email = account.email;
    if (_emailConfirmed == false && !account.isGuest && email != null) {
      return StatusCard(
        title: 'Confirm your email address',
        lines: [
          'Open the link we sent to $email. You need to confirm your address '
              'before you can post in the community.',
        ],
        tone: StatusTone.attention,
        icon: AppIcons.mail,
        leadsWithActions: true,
        actions: [
          ModernButton(
            text: 'Send the email again',
            isOutlined: true,
            onPressed: _sendEmailAgain,
          ),
        ],
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final account = _shown.account;
    final guest = account.isGuest;
    final backup = describeBackup(
      account,
      DateTime.now(),
      is24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    const between = SizedBox(height: AppSpace.section);

    // The transparent Material draws ink for the rows above the canvas.
    return Material(
      type: MaterialType.transparency,
      child: SettingsScroll(
        children: [
          ProfileHeader(
            image: _shown.image,
            name: account.name,
            account: guest
                ? 'Using ParkiWell without an account'
                : account.email,
            onEdit: () => showEditProfileSheet(context),
          ),
          if (_notice(backup) case final notice?) ...[
            const SizedBox(height: AppSpace.s6),
            notice,
          ],
          between,
          GroupedSection(
            header: 'Home and goals',
            children: [
              ValueRow(
                title: 'Health priorities',
                subtitle: _shown.priorities,
                onTap: () => openHealthPriorities(context, confirms: true),
              ),
              ValueRow(
                title: 'Weekly goals',
                subtitle: describeGoals(
                  movement: _shown.movementGoal,
                  speech: _shown.speechGoal,
                ),
                onTap: _changeGoals,
              ),
            ],
          ),
          between,
          GroupedSection(
            header: 'Preferences',
            children: [
              ValueRow(
                title: 'Medication reminders',
                value: _reminderValue,
                onTap: () => _open(const RemindersPage()),
              ),
              ValueRow(
                title: 'Appearance',
                value: _shown.appearance.label,
                onTap: () => _open(const AppearancePage()),
              ),
              if (motionCoachAvailable)
                ValueRow(
                  title: 'Motion Coach',
                  value: 'Spoken feedback ${_shown.speaks ? 'on' : 'off'}',
                  onTap: () => _open(const CoachingPage()),
                ),
              if (!guest)
                ValueRow(
                  title: 'Community privacy',
                  subtitle: 'Your name and blocked members',
                  value: switch (_realName) {
                    null => null,
                    true => 'Real name',
                    false => 'Alias',
                  },
                  onTap: () => _open(const CommunityPrivacyPage()),
                ),
            ],
          ),
          between,
          GroupedSection(
            header: 'Your data',
            children: [
              ValueRow(
                title: 'Backup and data',
                value: backup.short,
                onTap: _openBackup,
              ),
              ValueRow(
                title: 'Share a summary',
                subtitle: 'For you or your care team',
                onTap: () => _open(const RecordSummaryScreen()),
              ),
              if (guest)
                ValueRow(
                  title: 'Erase all data',
                  isDestructive: true,
                  onTap: () => _open(const ErasePage(isGuest: true)),
                ),
            ],
          ),
          between,
          GroupedSection(
            children: [
              ValueRow(
                title: 'Help and about',
                onTap: () => _open(const HelpPage()),
              ),
              if (!guest)
                ValueRow(
                  title: 'Account',
                  value: describeSession(account),
                  onTap: () =>
                      _open(AccountPage(readAccount: widget.readAccount)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The weekly goals in the words of the page that sets them.
String describeGoals({required int movement, required int speech}) {
  String goal(int count) => count == 0 ? 'no goal' : '$count per week';
  return movement == 0 && speech == 0
      ? 'No goals set'
      : 'Movement: ${goal(movement)}\nSpeech: ${goal(speech)}';
}
