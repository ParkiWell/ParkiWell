import 'package:flutter/material.dart';

import '../Recovery/goal_editor_sheet.dart';
import '../profile/care_focus_view.dart';
import '../profile/profile_facts.dart';
import '../profile/profile_sections.dart';
import '../screens/account_screen.dart';
import '../settings/settings_widgets.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/edit_profile_sheet.dart';
import '../widgets/reveal.dart';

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

class _ProfileScreenState extends State<ProfileScreen> {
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
    _lifecycle = AppLifecycleListener(onResume: _refreshFacts);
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
    _refreshFacts();
    if (accountChanged) _checkEmail();
  }

  void _refreshFacts() => setState(() => _facts = ProfileFacts.of(_singleton));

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
    _sendingEmail = false;
    sent ? HapticUtils.success() : HapticUtils.error();
    showSettingsMessage(
      messenger,
      sent
          ? 'Sent. Open the email and tap the link in it.'
          : 'The email could not be sent. Try again in a few minutes.',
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
      child: SingleChildScrollView(
        padding: pagePadding(context),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxContentWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Reveal(
                  child: ProfileHero(
                    image: _version.image,
                    name: _singleton.hasPersonalName
                        ? _version.name.trim()
                        : null,
                    detail: facts.recordsSince(DateTime.now()),
                    onEdit: () => showEditProfileSheet(context),
                  ),
                ),
                if (showVerify) ...[
                  const SizedBox(height: 20),
                  SettingsNotice(
                    title: 'Confirm your email',
                    body:
                        'We sent a link to $email. Open it before you post in '
                        'the community.',
                    actionLabel: 'Send it again',
                    onAction: _resendVerificationEmail,
                  ),
                ],
                const SizedBox(height: 28),
                Reveal(
                  delay: const Duration(milliseconds: 120),
                  child: facts.isNew
                      ? FirstRecordsPrompt(
                          onAddMedication: () => _open('/editScheduleScreen'),
                          onLogSymptom: () => _open('/editLogScreen'),
                        )
                      : WeeklyGoalsCard(
                          week: facts.week,
                          onChange: _changeGoals,
                        ),
                ),
                const SizedBox(height: AppSpace.section),
                const CareFocusView(),
                const SizedBox(height: AppSpace.section),
                if (facts.isNew)
                  WeeklyGoalsCard(week: facts.week, onChange: _changeGoals)
                else
                  RecordsSection(
                    facts: facts,
                    posts: guest ? null : _version.posts,
                    onSymptoms: () => _open(
                      facts.symptoms == 0 ? '/editLogScreen' : '/logScreen',
                    ),
                    onMedications: () => _open(
                      facts.medications.isEmpty
                          ? '/editScheduleScreen'
                          : '/scheduleScreen',
                    ),
                    onPractice: () => _singleton.setPage(_recoveryTab),
                    onCommunity: () => _singleton.setPage(_communityTab),
                  ),
                if (guest && _singleton.isCloudConfigured) ...[
                  const SizedBox(height: 24),
                  CanvasRow(
                    title: 'Create an account',
                    subtitle: 'Your records are on this phone only',
                    onTap: () =>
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
