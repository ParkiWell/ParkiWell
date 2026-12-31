import 'package:flutter/material.dart';

import '../Recovery/goal_editor_sheet.dart';
import '../legal/legal_acceptance.dart';
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_coach_preferences.dart';
import '../motion_coach/motion_session_history.dart';
import '../profile/care_focus_view.dart';
import '../profile/profile_sections.dart';
import '../services/auth_message.dart';
import '../services/care_focus.dart';
import '../services/cloud_backend_service.dart';
import '../settings/account_page.dart';
import '../settings/account_snapshot.dart';
import '../settings/appearance_page.dart';
import '../settings/backup_page.dart';
import '../settings/coaching_page.dart';
import '../settings/community_privacy_page.dart';
import '../settings/erase_page.dart';
import '../settings/help_page.dart';
import '../settings/reminder_state.dart';
import '../settings/settings_widgets.dart';
import '../settings/theme_preview.dart';
import '../singleton.dart';
import '../summary/health_summary_screen.dart';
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
  bool hasRecords,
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
  final _coaching = MotionCoachPreferences.shared;
  late final Listenable _stores = Listenable.merge([
    _singleton,
    _coaching,
    CareFocusStore.shared,
  ]);
  late _Shown _shown = _read();

  // These are stored outside the memory of the app, and are read again when the
  // person comes back to this tab.
  bool _isOnTab = false;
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
    hasRecords:
        _singleton.log.isNotEmpty ||
        _singleton.schedule.isNotEmpty ||
        _singleton.medicationEvents.isNotEmpty ||
        _singleton.recoverySessions.isNotEmpty,
  );

  @override
  void initState() {
    super.initState();
    _isOnTab = _singleton.page == AppTab.profile;
    _stores.addListener(_onChange);
    if (!_coaching.isLoaded) _coaching.load();
    _readRealName();
    _checkEmail();
  }

  @override
  void dispose() {
    _stores.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    final isOnTab = _singleton.page == AppTab.profile;
    if (isOnTab && !_isOnTab) _readRealName();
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

  Future<void> _readRealName() async {
    final realName = await _singleton.getCommunityUseRealName();
    if (!mounted || realName == _realName) return;
    _realName = realName;
    updateWhenShown();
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
    if (mounted) await _readRealName();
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
    if (account.isGuest) {
      return GuestRecordsCard(
        hasRecords: _shown.hasRecords,
        accountsAvailable: account.accountsAvailable,
      );
    }
    final email = account.email;
    if (_emailConfirmed == false && !account.isGuest && email != null) {
      return StatusCard(
        title: 'Confirm your email address',
        lines: [
          'Open the link we sent to $email to confirm your address. After '
              'that, you can post in the community.',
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
        isTab: true,
        children: [
          const TabTitle('Profile'),
          const SizedBox(height: AppSpace.s2),
          ProfileHeader(
            image: _shown.image,
            name: account.name,
            account: guest ? null : account.email,
            onEdit: () => showEditProfileSheet(context),
          ),
          if (_notice(backup) case final notice?) ...[
            const SizedBox(height: AppSpace.s4),
            notice,
          ],
          between,
          GroupedSection(
            header: 'Home screen and goals',
            children: [
              ValueRow(
                title: 'Home screen',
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
              const RemindersRow(),
              ValueRow(
                title: 'Appearance',
                value: _shown.appearance.label,
                onTap: () => _open(const AppearancePage()),
              ),
              // The page also withdraws the consent and stops the backup of the
              // results, which has to work while Motion Coach is switched off.
              if (motionCoachAvailable ||
                  LegalAcceptance.shared.has(LegalConsent.motionCoach) ||
                  MotionSessionHistory.shared.entries.isNotEmpty)
                ValueRow(
                  title: 'Motion Coach',
                  value: 'Spoken feedback ${_shown.speaks ? 'on' : 'off'}',
                  onTap: () => _open(const CoachingPage()),
                ),
            ],
          ),
          between,
          GroupedSection(
            header: 'Data and privacy',
            children: [
              ValueRow(
                title: 'Backup and data',
                value: backup.short,
                onTap: _openBackup,
              ),
              ValueRow(
                title: 'Health summary',
                subtitle: 'To share with your doctor or keep for yourself',
                onTap: () => _open(const HealthSummaryScreen()),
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
          if (!guest) ...[
            between,
            GroupedSection(
              children: [
                ValueRow(
                  title: 'Account',
                  value: describeSession(account),
                  onTap: () =>
                      _open(AccountPage(readAccount: widget.readAccount)),
                ),
              ],
            ),
          ],
          between,
          GroupedSection(
            children: [
              ValueRow(
                title: 'Help and about',
                onTap: () => _open(const HelpPage()),
              ),
            ],
          ),
          // Far from every other row, so no missed tap lands here.
          if (guest) ...[
            between,
            GroupedSection(
              children: [
                ValueRow(
                  title: 'Erase all data',
                  isDestructive: true,
                  onTap: () => _open(const ErasePage(isGuest: true)),
                ),
              ],
            ),
          ],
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
