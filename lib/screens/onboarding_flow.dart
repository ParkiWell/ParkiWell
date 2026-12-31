import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../legal/legal_consent.dart';
import '../motion_coach/motion_coach_preview.dart';
import '../Recovery/recovery_data.dart' show exerciseCountRule;
import '../profile/care_focus_view.dart' show PriorityChoices, careFocusWords;
import '../services/care_focus.dart';
import '../services/cloud_backend_service.dart';
import '../services/tutorial_service.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart' show GroupedSection, scaledIconSize;
import '../widgets/labeled_field.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/logo_3d.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/silk.dart';
import '../widgets/weekly_goal.dart';
import 'account_screen.dart';
import 'setup_records_vault.dart';

/// The stages of setup, in order. [account] is a side path from [welcome]
/// and [records].
enum SetupStage { welcome, coach, name, focus, goals, records, account, ready }

/// First launch: a welcome, an introduction to Motion Coach, two or three short
/// questions, and a choice between an account and none. No question needs an
/// answer.
///
/// The opening is one sequence. The mark draws itself, the silk spreads out
/// from it, and the words arrive. The same cloth and mark then stay on screen
/// for the whole flow: each stage rearranges the cloth, and the mark spins
/// when an answer changes.
class OnboardingFlowScreen extends StatefulWidget {
  final VoidCallback onComplete;

  const OnboardingFlowScreen({super.key, required this.onComplete});

  @override
  State<OnboardingFlowScreen> createState() => _OnboardingFlowScreenState();
}

class _OnboardingFlowScreenState extends State<OnboardingFlowScreen>
    with SingleTickerProviderStateMixin {
  static const double _maxWidth = 520;
  static const List<SetupStage> _steps = [
    SetupStage.coach,
    SetupStage.name,
    SetupStage.focus,
    SetupStage.goals,
    SetupStage.records,
  ];

  final _singleton = Singleton();
  final _nameController = TextEditingController();
  final _nameFocus = FocusNode();

  SetupStage _stage = SetupStage.welcome;
  SetupStage _accountReturn = SetupStage.welcome;
  bool _accountSignIn = false;
  bool _forward = true;
  bool _saving = false;
  bool _agreed = LegalAcceptance.shared.hasAcceptedTerms;
  bool _showAgreementError = false;
  final GlobalKey _agreementKey = GlobalKey();

  late final AnimationController _opening = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  )..addListener(_onOpening);
  late final Animation<double> _markDraws = CurvedAnimation(
    parent: _opening,
    curve: const Interval(0.04, 0.46, curve: Curves.easeInOutSine),
  );
  late final Animation<double> _silkOpens = CurvedAnimation(
    parent: _opening,
    curve: const Interval(0.44, 0.92, curve: Curves.easeInOutCubic),
  );

  /// When each haptic of the opening plays, as a fraction of it: the mark
  /// starts, grows, and completes, and the cloth lets go.
  static const _openingBeats = [0.05, 0.20, 0.33, 0.46];
  int _beatsFelt = 0;
  bool _openingStarted = false;

  /// True once the mark rises to its place and the words may arrive.
  bool _arrived = false;

  /// True while the cloth covers the screen on the way to Home.
  bool _leaving = false;

  Priorities _priorities = Priorities.none;
  int _speechGoal = 0;
  int _movementGoal = 0;

  /// Weekly goals matter to a person who wants to practice.
  bool get _asksGoals =>
      _priorities.includes(CareFocus.movement) ||
      _priorities.includes(CareFocus.speech);

  bool get _still => MediaQuery.disableAnimationsOf(context);

  String get _name => _nameController.text.trim();

  @override
  void initState() {
    super.initState();
    if (_singleton.hasPersonalName) _nameController.text = _singleton.name;
    _nameController.addListener(() => setState(() {}));
    _singleton.accountLink.addListener(_onAccountLink);
    // A link can also start the app.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onAccountLink());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_openingStarted && !_still) return;
    _openingStarted = true;
    if (_still) {
      _beatsFelt = _openingBeats.length;
      _arrived = true;
      _opening.value = 1;
    } else {
      _opening.forward();
    }
  }

  void _onOpening() {
    final t = _opening.value;
    while (_beatsFelt < _openingBeats.length &&
        t >= _openingBeats[_beatsFelt]) {
      _beatsFelt++;
      switch (_beatsFelt) {
        case 1 || 2:
          HapticUtils.selectionClick();
        case 3:
          HapticUtils.lightImpact();
        default:
          HapticUtils.mediumImpact();
      }
    }
    if (!_arrived && t >= 0.56) setState(() => _arrived = true);
  }

  @override
  void dispose() {
    _singleton.accountLink.removeListener(_onAccountLink);
    _opening.dispose();
    _nameController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _goTo(SetupStage stage, {bool forward = true}) {
    if (stage == _stage) return;
    FocusManager.instance.primaryFocus?.unfocus();
    HapticUtils.mediumImpact();
    setState(() {
      _forward = forward;
      _stage = stage;
    });
  }

  void _back() {
    switch (_stage) {
      case SetupStage.account:
        _goTo(_accountReturn, forward: false);
      case SetupStage.welcome || SetupStage.ready:
        break;
      case SetupStage.records when !_asksGoals:
        _goTo(SetupStage.focus, forward: false);
      default:
        _goTo(SetupStage.values[_stage.index - 1], forward: false);
    }
  }

  void _openAccount({required bool signIn}) {
    _accountReturn = _stage;
    _accountSignIn = signIn;
    _goTo(SetupStage.account);
  }

  /// Opens the account stage for a link from an email that arrives on another
  /// stage. The answers given so far belong to the account.
  void _onAccountLink() {
    final link = _singleton.accountLink.value;
    if (!mounted || link == null || _leaving || AccountScreen.isOpen) return;
    _accountReturn = _stage == SetupStage.welcome
        ? SetupStage.welcome
        : SetupStage.records;
    _accountSignIn = link is ExpiredLink;
    _goTo(SetupStage.account);
  }

  Future<void> _saveAnswers() async {
    // An area that was chosen and then taken back leaves no goal behind.
    int goal(CareFocus focus, int value) =>
        _priorities.includes(focus) ? value : 0;
    unawaited(
      _singleton.setTherapyGoals(
        weeklySpeech: goal(CareFocus.speech, _speechGoal),
        weeklyPhysical: goal(CareFocus.movement, _movementGoal),
      ),
    );
    await CareFocusStore.shared.save(
      _priorities.chosen,
      first: _priorities.first,
    );
  }

  Future<void> _continueWithoutAccount() async {
    if (_saving) return;
    if (!_agreed) {
      HapticUtils.error();
      setState(() => _showAgreementError = true);
      // At large text the box can be scrolled out of view.
      if (_agreementKey.currentContext case final box?) {
        unawaited(
          Scrollable.ensureVisible(
            box,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            duration: _still
                ? Duration.zero
                : const Duration(milliseconds: 260),
          ),
        );
      }
      return;
    }
    setState(() => _saving = true);
    await LegalAcceptance.shared.acceptTerms();
    final saved = await _singleton.createLocalOnlyUser(displayName: _name);
    if (saved) await _saveAnswers();
    if (!mounted) return;
    setState(() => _saving = false);
    if (!saved) {
      HapticUtils.error();
      showAppMessage(context, "Couldn't save your setup. Try again.");
      return;
    }
    _goTo(SetupStage.ready);
    HapticUtils.success();
  }

  Future<void> _onAccountReady() async {
    // A returning person already has goals and a focus in mind, so only a
    // new sign-up stores the answers from setup.
    if (_accountReturn == SetupStage.records) {
      await _saveAnswers();
      if (mounted) _goTo(SetupStage.ready);
    } else {
      // Weekly goals are not in the account, and nobody has chosen any here.
      unawaited(_singleton.setTherapyGoals(weeklySpeech: 0, weeklyPhysical: 0));
      unawaited(CareFocusStore.shared.setAsksAgain(true));
      await _finish(showTour: false);
    }
  }

  Future<void> _finish({required bool showTour}) async {
    if (_leaving) return;
    final tutorial = TutorialService();
    await (showTour ? tutorial.resetTutorial() : tutorial.markCompleted());
    _singleton.setFirstTime(false);
    _singleton.setPage(AppTab.home);
    if (!mounted) return;
    if (!_still) {
      HapticUtils.mediumImpact();
      setState(() => _leaving = true);
      await Future<void>.delayed(const Duration(milliseconds: 620));
    }
    if (mounted) widget.onComplete();
  }

  /// The fraction of the screen the cloth covers on each stage. Words on it are
  /// hard to read, so it stays behind the header on a stage without a picture
  /// or the mark. Large text needs the same room on every stage.
  double _horizon(MediaQueryData media, bool largeText, bool keyboardOpen) {
    if (_leaving || !_arrived) return 1.4;
    if (largeText || keyboardOpen) return 0.16;
    return switch (_stage) {
      SetupStage.welcome || SetupStage.ready when _heroSize(media) == 0 => 0.16,
      // A little past the mark, so the cloth ends above the words.
      SetupStage.welcome => _markRoom(media) / media.size.height + 0.17,
      SetupStage.ready => _markRoom(media) / media.size.height + 0.11,
      SetupStage.coach when _coachPicture > 0 => 0.66,
      SetupStage.records when _recordsPicture > 0 => 0.54,
      SetupStage.coach ||
      SetupStage.name ||
      SetupStage.focus ||
      SetupStage.goals ||
      SetupStage.records => 0.18,
      SetupStage.account => 0.10,
    };
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final largeText = usesLargeText(context);
    final keyboardOpen = media.viewInsets.bottom > 0;

    return PopScope(
      canPop: _stage == SetupStage.welcome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: context.colors.background,
        resizeToAvoidBottomInset: false,
        body: Stack(
          fit: StackFit.expand,
          children: [
            SilkBackdrop(
              horizon: _horizon(media, largeText, keyboardOpen),
              phase: _stage.index * 0.85,
              calm: _stage == SetupStage.ready ? 0.7 : 0.2,
              duration: Duration(
                milliseconds: _leaving
                    ? 640
                    : _opening.isCompleted
                    ? 900
                    : 1500,
              ),
              bloom: _silkOpens,
              bloomCenter: const Offset(0.5, 0.46),
            ),
            if (_arrived)
              AnimatedOpacity(
                opacity: _leaving ? 0 : 1,
                duration: const Duration(milliseconds: 240),
                child: Padding(
                  // The account page moves above the keyboard by itself.
                  padding: EdgeInsets.only(
                    bottom: _stage == SetupStage.account
                        ? 0
                        : media.viewInsets.bottom,
                  ),
                  child: _buildStageSwitcher(),
                ),
              ),
            _buildMark(media, largeText),
          ],
        ),
      ),
    );
  }

  /// How much taller words are than at the ordinary text size.
  double get _growth => MediaQuery.textScalerOf(context).scale(16) / 16;

  /// The height above the words of the first and the last stage. With the
  /// buttons they need about 510 and 300 pixels at the ordinary text size.
  double _markRoom(MediaQueryData media) =>
      media.size.height -
      media.padding.top -
      (_stage == SetupStage.ready ? 300 : 510) * _growth;

  /// The size of the mark above the words of the first and the last stage. It is
  /// 0 when the words need the room.
  double _heroSize(MediaQueryData media) {
    final size = _markRoom(media) * 0.80;
    if (usesLargeText(context) || size < 76) return 0;
    return math.min(size, _stage == SetupStage.ready ? 270 : 250);
  }

  Widget _buildMark(MediaQueryData media, bool largeText) {
    final height = media.size.height;
    final top = media.padding.top;
    final room = _markRoom(media);
    final hero = _heroSize(media);
    // The questions are the main thing on their stages, so the mark is small
    // there and sits at the upper right, level with the back button.
    final (double size, double x, double y) = switch (_stage) {
      _ when !_arrived => (250, 0, height * 0.46),
      SetupStage.welcome when hero > 0 => (hero, 0, top + room * 0.52),
      SetupStage.ready when hero > 0 => (hero, 0, top + room * 0.46),
      // Without room above them, the words start at the top of these stages.
      SetupStage.account ||
      SetupStage.welcome ||
      SetupStage.ready => (0, 1, top + 38),
      _ => (76, 0.94, top + 38),
    };
    final shown = !_leaving && size > 0;

    return AnimatedPositioned(
      duration: _still ? Duration.zero : const Duration(milliseconds: 900),
      curve: Curves.easeInOutCubicEmphasized,
      left: (media.size.width - size) * (x + 1) / 2,
      top: y - size / 2,
      width: math.max(size, 1),
      height: math.max(size, 1),
      child: AnimatedScale(
        scale: shown ? 1 : (_leaving ? 1.7 : 0.4),
        duration: _still ? Duration.zero : const Duration(milliseconds: 600),
        curve: _leaving ? Curves.easeIn : Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: _still ? Duration.zero : const Duration(milliseconds: 360),
          child: LayoutBuilder(
            // The logo is on most stages, and a screen reader names it once.
            builder: (context, box) => ExcludeSemantics(
              excluding: _stage != SetupStage.welcome,
              child: Logo3D(
                size: box.maxWidth,
                grow: _markDraws,
                pulse: (
                  _stage,
                  _name,
                  _priorities.first,
                  _priorities.chosen.length,
                  _speechGoal,
                  _movementGoal,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStageSwitcher() {
    return AnimatedSwitcher(
      duration: _still ? Duration.zero : const Duration(milliseconds: 420),
      reverseDuration: _still
          ? Duration.zero
          : const Duration(milliseconds: 200),
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final isIncoming = child.key == ValueKey<SetupStage>(_stage);
        final shift = (isIncoming ? 0.07 : -0.05) * (_forward ? 1 : -1);
        return IgnorePointer(
          ignoring: !isIncoming,
          child: FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(begin: Offset(shift, 0), end: Offset.zero)
                  .chain(CurveTween(curve: Curves.easeOutCubic))
                  .animate(animation),
              child: child,
            ),
          ),
        );
      },
      child: KeyedSubtree(
        key: ValueKey<SetupStage>(_stage),
        child: switch (_stage) {
          SetupStage.welcome => _buildWelcome(),
          SetupStage.coach => _buildCoach(),
          SetupStage.name => _buildName(),
          SetupStage.focus => _buildFocus(),
          SetupStage.goals => _buildGoals(),
          SetupStage.records => _buildRecords(),
          SetupStage.account => AccountScreen(
            startInSignIn: _accountSignIn,
            displayName: _name,
            onBack: _back,
            onComplete: _onAccountReady,
          ),
          SetupStage.ready => _buildReady(),
        },
      ),
    );
  }

  Widget _buildWelcome() {
    final colors = context.colors;
    final features = [
      (
        AppIcons.medication,
        colors.medication,
        'Medication tracking and reminders',
      ),
      (AppIcons.symptom, colors.symptom, 'Symptom tracking and history'),
      (
        AppIcons.motionCoach,
        colors.movement,
        'Motion Coach, movement videos, and speech videos',
      ),
    ];
    return _StageFrame(
      maxWidth: _maxWidth,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Reveal(
            delay: const Duration(milliseconds: 260),
            duration: const Duration(milliseconds: 900),
            rise: 30,
            blur: 10,
            child: Semantics(
              header: true,
              child: WholeWordText(
                'Welcome to ParkiWell',
                style: Theme.of(context).textTheme.displayMedium,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s2),
          Reveal(
            delay: const Duration(milliseconds: 420),
            child: WholeWordText(
              "Support for everyday life with Parkinson's. You don't need an "
              'account to use it.',
              style: _descriptionStyle(),
            ),
          ),
          const SizedBox(height: AppSpace.s6),
          for (final (index, (icon, color, text)) in features.indexed) ...[
            if (index > 0) const SizedBox(height: AppSpace.s4),
            Reveal(
              delay: Duration(milliseconds: 560 + index * 120),
              child: _IconLine(icon: icon, color: color, text: text),
            ),
          ],
        ],
      ),
      actions: [
        Reveal(
          delay: const Duration(milliseconds: 960),
          child: ModernButton(
            text: 'Get started',
            onPressed: () => _goTo(SetupStage.coach),
          ),
        ),
        Reveal(
          delay: const Duration(milliseconds: 1060),
          child: ModernButton(
            text: 'I already have an account',
            isOutlined: true,
            onPressed: () => _openAccount(signIn: true),
          ),
        ),
      ],
    );
  }

  TextStyle? _descriptionStyle() => Theme.of(
    context,
  ).textTheme.bodyLarge?.copyWith(color: context.colors.textSecondary);

  /// The room for a picture above words and buttons that need [reserved]
  /// pixels at the ordinary text size. It is 0 when a picture would be too small
  /// to read, and with large text, which needs the room.
  double _pictureHeight({required double reserved}) {
    if (usesLargeText(context)) return 0;
    final room =
        (MediaQuery.sizeOf(context).height - reserved * _growth) * 0.94;
    return room < 130 ? 0 : math.min(room, 440);
  }

  double get _coachPicture => _pictureHeight(reserved: 505);
  double get _recordsPicture =>
      _pictureHeight(reserved: _singleton.isCloudConfigured ? 700 : 645);

  Widget _buildCoach() {
    final height = _coachPicture;
    return _buildQuestion(
      picture: height == 0 ? null : MotionCoachPreview(height: height),
      title: 'Meet Motion Coach',
      detail:
          "Motion Coach uses your phone's camera to count repetitions and "
          'give feedback as you exercise.',
      child: _IconLine(
        icon: AppIcons.lock,
        color: context.colors.primary,
        text: 'Video is processed on your device and is never uploaded.',
        isQuiet: true,
      ),
      childGap: AppSpace.s4,
      actions: [
        ModernButton(text: 'Continue', onPressed: () => _goTo(SetupStage.name)),
      ],
    );
  }

  /// A stage with its place in the setup. With [leadsWithControl] large text
  /// puts [child] before [detail], which can fill the screen there.
  Widget _buildQuestion({
    required String title,
    required String detail,
    Widget? picture,
    Widget? child,
    double childGap = AppSpace.s6,
    bool leadsWithControl = false,
    required List<Widget> actions,
  }) {
    final step = _steps.indexOf(_stage);
    final leads = leadsWithControl && usesLargeText(context);
    final explanation = Reveal(
      delay: const Duration(milliseconds: 140),
      child: WholeWordText(detail, style: _descriptionStyle()),
    );
    return _StageFrame(
      maxWidth: _maxWidth,
      restsOnActions: picture != null,
      header: _SetupHeader(
        step: step,
        count: _steps.length,
        onBack: _back,
        still: _still,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (picture != null) ...[
            picture,
            const SizedBox(height: AppSpace.s6),
          ],
          Reveal(
            delay: const Duration(milliseconds: 80),
            blur: 6,
            child: Semantics(
              header: true,
              child: WholeWordText(
                title,
                style: Theme.of(context).textTheme.headlineLarge,
              ),
            ),
          ),
          if (!leads) ...[const SizedBox(height: AppSpace.s2), explanation],
          if (child != null) ...[
            SizedBox(height: childGap),
            Reveal(delay: const Duration(milliseconds: 200), child: child),
          ],
          if (leads) ...[const SizedBox(height: AppSpace.s4), explanation],
        ],
      ),
      actions: actions,
    );
  }

  Widget _buildName() {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return _buildQuestion(
      title: 'What should we call you?',
      detail: 'Your name appears in your profile.',
      leadsWithControl: true,
      child: LabeledField(
        label: 'First name (optional)',
        child: TextField(
          controller: _nameController,
          focusNode: _nameFocus,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.givenName],
          onSubmitted: (_) => _goTo(SetupStage.focus),
        ),
      ),
      actions: [
        ModernButton(
          text: 'Continue',
          onPressed: () => _goTo(SetupStage.focus),
        ),
        // Someone who is typing has decided to give a name, and the field
        // needs the room above the keyboard.
        if (!keyboardOpen)
          TextActionButton(
            text: 'Skip for now',
            onPressed: () {
              _nameController.clear();
              _goTo(SetupStage.focus);
            },
          ),
      ],
    );
  }

  Widget _buildFocus() {
    return _buildQuestion(
      title: 'What should Home show first?',
      detail: 'Doses you need to record always come first.',
      child: PriorityChoices(
        value: _priorities,
        isTitled: false,
        onChanged: (next) => setState(() => _priorities = next),
      ),
      actions: [
        ModernButton(
          text: 'Continue',
          onPressed: () =>
              _goTo(_asksGoals ? SetupStage.goals : SetupStage.records),
        ),
      ],
    );
  }

  /// Asks only about the practice that the person chose. Both goals start at
  /// none, so a tap on Continue accepts nothing that nobody chose.
  Widget _buildGoals() {
    Widget row(Widget child) =>
        Padding(padding: const EdgeInsets.all(AppSpace.card), child: child);
    final movement = _priorities.includes(CareFocus.movement);
    return _buildQuestion(
      title: 'Would you like a weekly goal?',
      detail:
          "Choose how many sessions you'd like to complete each week, or "
          'continue without a goal.${movement ? ' $exerciseCountRule' : ''}',
      leadsWithControl: true,
      child: GroupedSection(
        children: [
          if (movement)
            row(
              WeeklyGoalStepper(
                label: 'Movement sessions',
                value: _movementGoal,
                onChanged: (value) => setState(() => _movementGoal = value),
              ),
            ),
          if (_priorities.includes(CareFocus.speech))
            row(
              WeeklyGoalStepper(
                label: 'Speech sessions',
                value: _speechGoal,
                onChanged: (value) => setState(() => _speechGoal = value),
              ),
            ),
        ],
      ),
      actions: [
        ModernButton(
          text: 'Continue',
          onPressed: () => _goTo(SetupStage.records),
        ),
      ],
    );
  }

  Widget _buildRecords() {
    final canCreateAccount = _singleton.isCloudConfigured;
    final height = _recordsPicture;
    return _buildQuestion(
      picture: height == 0 ? null : SetupRecordsVault(height: height),
      title: canCreateAccount
          ? 'Use ParkiWell without an account'
          : 'Your records stay on this device',
      detail: canCreateAccount
          ? 'Your records are encrypted and stored on this device. You can '
                'create an account now or later to back them up.'
          : 'Your records are encrypted and stored only on this device. You '
                'can export a backup file from Profile.',
      child: TermsAgreement(
        key: _agreementKey,
        isChecked: _agreed,
        onChanged: (value) => setState(() => _agreed = value),
        showError: _showAgreementError,
      ),
      actions: [
        ModernButton(
          text: canCreateAccount
              ? 'Continue without an account'
              : 'Finish setup',
          isLoading: _saving,
          onPressed: _continueWithoutAccount,
        ),
        if (canCreateAccount)
          ModernButton(
            text: 'Create an account',
            isOutlined: true,
            onPressed: () async {
              if (_saving) return;
              // The account page asks for the agreement if it is missing.
              if (_agreed) await LegalAcceptance.shared.acceptTerms();
              if (mounted) _openAccount(signIn: false);
            },
          ),
      ],
    );
  }

  Widget _buildReady() {
    return _StageFrame(
      maxWidth: _maxWidth,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Reveal(
            delay: const Duration(milliseconds: 260),
            duration: const Duration(milliseconds: 800),
            blur: 10,
            child: Semantics(
              header: true,
              liveRegion: true,
              child: WholeWordText(
                _name.isEmpty ? "You're all set." : "You're all set, $_name.",
                style: Theme.of(context).textTheme.displaySmall,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s2),
          Reveal(
            delay: const Duration(milliseconds: 420),
            child: WholeWordText(switch (_priorities.first) {
              null => 'Home shows your doses and activities for today.',
              CareFocus.medications => 'Home starts with your medications.',
              final first =>
                'Home starts with '
                    '${careFocusWords(first).label.toLowerCase()}, after any '
                    'dose you need to record.',
            }, style: _descriptionStyle()),
          ),
        ],
      ),
      actions: [
        Reveal(
          delay: const Duration(milliseconds: 560),
          child: ModernButton(
            text: 'Go to Home',
            onPressed: () => unawaited(_finish(showTour: false)),
          ),
        ),
        Reveal(
          delay: const Duration(milliseconds: 660),
          child: ModernButton(
            text: 'Take a quick tour',
            isOutlined: true,
            onPressed: () => unawaited(_finish(showTour: true)),
          ),
        ),
      ],
    );
  }
}

/// The layout of one stage: an optional header, a body that scrolls when it
/// needs more room, and actions pinned in reach of a thumb.
class _StageFrame extends StatelessWidget {
  final double maxWidth;
  final Widget? header;
  final Widget body;
  final List<Widget> actions;

  /// Places the body just above the actions, for a stage with a picture or
  /// the mark in the space above. A question starts under the header.
  final bool restsOnActions;

  const _StageFrame({
    required this.maxWidth,
    required this.body,
    required this.actions,
    this.header,
    this.restsOnActions = true,
  });

  @override
  Widget build(BuildContext context) {
    final largeText = usesLargeText(context);
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?header,
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => _BottomFade(
                    // A question can be longer than a small screen.
                    enabled: largeText || !restsOnActions,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.gutter,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: Column(
                          mainAxisAlignment: restsOnActions && !largeText
                              ? MainAxisAlignment.end
                              : MainAxisAlignment.start,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!restsOnActions)
                              const SizedBox(height: AppSpace.s6),
                            body,
                            const SizedBox(height: AppSpace.s6),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.gutter,
                  AppSpace.s2,
                  AppSpace.gutter,
                  AppSpace.s3,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, action) in actions.indexed) ...[
                      if (index > 0) const SizedBox(height: AppSpace.s3),
                      action,
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fades out the lower edge of [child], which shows that a page goes on under
/// the buttons.
class _BottomFade extends StatelessWidget {
  final bool enabled;
  final Widget child;

  const _BottomFade({required this.enabled, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [Colors.black, Colors.black, Colors.transparent],
        stops: [0, math.max(0, 1 - AppSpace.s6 / bounds.height), 1],
      ).createShader(bounds),
      child: child,
    );
  }
}

class _SetupHeader extends StatelessWidget {
  final int step;
  final int count;
  final VoidCallback onBack;
  final bool still;

  const _SetupHeader({
    required this.step,
    required this.count,
    required this.onBack,
    required this.still,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: SizedBox(
        height: 60,
        child: Row(
          children: [
            GlassIconButton(
              icon: AppIcons.back,
              tooltip: 'Go back',
              onPressed: onBack,
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Semantics(
                label: 'Setup step ${step + 1} of $count',
                child: Row(
                  children: [
                    for (var i = 0; i < count; i++) ...[
                      if (i > 0) const SizedBox(width: 7),
                      Expanded(
                        child: AnimatedContainer(
                          duration: still
                              ? Duration.zero
                              : const Duration(milliseconds: 500),
                          curve: Curves.easeOutCubic,
                          height: 5,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(3),
                            // Two strengths of the text color stay apart over
                            // the cloth and over the page.
                            color: i <= step
                                ? colors.textPrimary
                                : colors.textPrimary.withValues(alpha: 0.24),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // The mark rests here.
            const SizedBox(width: 84),
          ],
        ),
      ),
    );
  }
}

/// A short line of text after an icon.
class _IconLine extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  /// True for supporting text.
  final bool isQuiet;

  const _IconLine({
    required this.icon,
    required this.color,
    required this.text,
    this.isQuiet = false,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: usesLargeText(context)
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Icon(icon, size: scaledIconSize(context, 24), color: color),
        const SizedBox(width: AppSpace.s3),
        Expanded(
          child: WholeWordText(
            text,
            style: isQuiet ? textTheme.bodyMedium : textTheme.titleSmall,
          ),
        ),
      ],
    );
  }
}
