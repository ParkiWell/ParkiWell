import 'package:flutter/material.dart';

import '../Recovery/goal_editor_sheet.dart';
import '../profile/profile_facts.dart';
import '../profile/profile_sections.dart';
import '../screens/account_screen.dart';
import '../settings/settings_widgets.dart';
import '../services/auth_message.dart';
import '../services/cloud_backend_service.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/edit_profile_sheet.dart';
import '../widgets/empty_state.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/status_card.dart';
import '../widgets/updates_while_shown.dart';

/// Everything about the person that this tab shows. An equal value means a
/// notification changed nothing here.
typedef _ProfileVersion = ({
  String name,
  String image,
  String email,
  bool isGuest,
  bool isMember,
  int records,
  int posts,
});

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with UpdatesWhileShown {
  /// Width limit that matches the Home tab on tablets.
  static const double _maxContentWidth = 760;

  static const int _recoveryTab = 2;
  static const int _communityTab = 3;

  final _singleton = Singleton();
  late final AppLifecycleListener _lifecycle;
  late _ProfileVersion _version = _readVersion();
  late ProfileFacts _facts = ProfileFacts.of(_singleton);
  bool? _emailVerified;
  bool _sendingEmail = false;

  _ProfileVersion _readVersion() => (
    name: _singleton.name,
    image: _singleton.image,
    email: _singleton.email,
    isGuest: _singleton.isGuest,
    isMember: _singleton.hasFullAccount,
    records: _singleton.healthDataVersion,
    posts: _singleton.postNum,
  );

  @override
  void initState() {
    super.initState();
    _singleton.addListener(_onChange);
    // "Today" and the week move on while the app is in the background.
    _lifecycle = AppLifecycleListener(onResume: updateWhenShown);
    _checkEmail();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _singleton.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    final next = _readVersion();
    if (next == _version) return;
    final accountChanged =
        next.isMember != _version.isMember || next.isGuest != _version.isGuest;
    _version = next;
    updateWhenShown();
    if (accountChanged) _checkEmail();
  }

  @override
  void applyUpdate() => _facts = ProfileFacts.of(_singleton);

  Future<void> _checkEmail() async {
    final verified = await _singleton.isCurrentUserEmailVerified();
    if (!mounted || verified == _emailVerified) return;
    setState(() => _emailVerified = verified);
  }

  Future<void> _resendVerificationEmail() async {
    if (_sendingEmail) return;
    _sendingEmail = true;
    final messenger = ScaffoldMessenger.of(context);
    final sent = await _singleton.resendEmailVerification(
      _singleton.email.trim(),
    );
    final failure = AuthMessage.emailNotSent(
      CloudBackendService().lastAuthFailure,
    );
    _sendingEmail = false;
    sent ? HapticUtils.success() : HapticUtils.error();
    showAppMessageOn(
      messenger,
      sent
          ? 'Verification email sent. Open the link to confirm your email '
                'address.'
          : '${failure.title}. ${failure.detail}',
    );
  }

  Future<void> _changeGoals() => showGoalEditorSheet(
    context,
    speechGoal: _singleton.weeklySpeechExerciseGoal,
    movementGoal: _singleton.weeklyPhysicalExerciseGoal,
    onSave: (speech, movement) {
      HapticUtils.success();
      _singleton.setTherapyGoals(
        weeklySpeech: speech,
        weeklyPhysical: movement,
      );
    },
  );

  void _open(String route) => Navigator.pushNamed(context, route);

  @override
  Widget build(BuildContext context) {
    final facts = _facts;
    final guest = _version.isGuest;
    final email = _version.email.trim();
    final showVerify = _emailVerified == false && !guest && email.contains('@');

    // The transparent Material draws ink for the rows above the canvas.
    return Material(
      type: MaterialType.transparency,
      child: PageScroll(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxContentWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Reveal(
                  child: ProfileHeader(
                    image: _version.image,
                    name: _singleton.hasPersonalName
                        ? _version.name.trim()
                        : null,
                    details: [
                      if (guest)
                        'Guest profile'
                      else if (_version.isMember)
                        'Signed in',
                      ?facts.firstRecordLine(DateTime.now()),
                    ],
                    onEdit: () => showEditProfileSheet(context),
                  ),
                ),
                if (showVerify) ...[
                  const SizedBox(height: AppSpace.s6),
                  StatusCard(
                    title: 'Confirm your email address',
                    lines: [
                      'Open the link we sent to $email. You need to confirm '
                          'your address before you can post in the community.',
                    ],
                    tone: StatusTone.attention,
                    icon: AppIcons.mail,
                    actions: [
                      ModernButton(
                        text: 'Resend email',
                        isOutlined: true,
                        onPressed: _resendVerificationEmail,
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpace.section),
                PrioritiesSection(week: facts.week, onEditGoals: _changeGoals),
                const SizedBox(height: AppSpace.section),
                RecordsSection(
                  facts: facts,
                  onMedications: () => _open(
                    facts.medications.isEmpty
                        ? '/editScheduleScreen'
                        : '/scheduleScreen',
                  ),
                  onSymptoms: () => _open(
                    facts.symptoms == 0 ? '/editLogScreen' : '/logScreen',
                  ),
                  onPractice: () => _singleton.setPage(_recoveryTab),
                ),
                if (!guest) ...[
                  const SizedBox(height: AppSpace.tight),
                  GroupedSection(
                    children: [
                      RecordRow(
                        title: 'Community posts',
                        subtitle: _version.posts == 0 ? 'No posts yet' : null,
                        value: _version.posts == 0 ? null : '${_version.posts}',
                        onTap: () => _singleton.setPage(_communityTab),
                      ),
                    ],
                  ),
                ],
                if (guest && _singleton.isCloudConfigured) ...[
                  const SizedBox(height: AppSpace.section),
                  EmptyState(
                    title: 'Create an account',
                    body:
                        'Your records are stored only on this device. Create '
                        'an account to back them up and participate in the '
                        'community.',
                    actionLabel: 'Create account',
                    isPrimary: false,
                    onAction: () =>
                        openSettingsPage<bool>(context, const AccountScreen()),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
