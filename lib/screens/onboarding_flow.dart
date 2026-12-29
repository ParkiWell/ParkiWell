import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../legal/legal_consent.dart';
import '../services/care_focus.dart';
import '../services/tutorial_service.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/logo_3d.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/silk.dart';
import 'account_screen.dart';
import 'setup_coach_preview.dart';
import 'setup_records_vault.dart';

/// The stages of setup, in order. [account] is a side path from [welcome]
/// and [records].
enum SetupStage { welcome, coach, name, focus, rhythm, records, account, ready }

/// First launch: a welcome, a look at the motion coach, three short
/// questions, and a choice about where records are kept. No account is
/// needed.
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
    SetupStage.rhythm,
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

  final Set<CareFocus> _focus = {};
  late int _speechGoal = _singleton.weeklySpeechExerciseGoal.clamp(0, 7);
  late int _movementGoal = _singleton.weeklyPhysicalExerciseGoal.clamp(0, 7);

  bool get _still => MediaQuery.disableAnimationsOf(context);

  String get _name => _nameController.text.trim();

  @override
  void initState() {
    super.initState();
    if (_singleton.hasPersonalName) _nameController.text = _singleton.name;
    _nameController.addListener(() => setState(() {}));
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
      default:
        _goTo(SetupStage.values[_stage.index - 1], forward: false);
    }
  }

  void _openAccount({required bool signIn}) {
    _accountReturn = _stage;
    _accountSignIn = signIn;
    _goTo(SetupStage.account);
  }

  Future<void> _saveAnswers() async {
    _singleton.setTherapyGoals(
      weeklySpeech: _speechGoal,
      weeklyPhysical: _movementGoal,
    );
    await CareFocusStore.shared.save(_focus);
  }

  Future<void> _continueWithoutAccount() async {
    if (_saving) return;
    setState(() => _saving = true);
    final saved = await _singleton.createLocalOnlyUser(displayName: _name);
    if (saved) await _saveAnswers();
    if (!mounted) return;
    setState(() => _saving = false);
    if (!saved) {
      HapticUtils.error();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Setup could not be saved. Please try again.'),
        ),
      );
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
      await _finish(showTour: false);
    }
  }

  Future<void> _finish({required bool showTour}) async {
    if (_leaving) return;
    final tutorial = TutorialService();
    await (showTour ? tutorial.resetTutorial() : tutorial.markCompleted());
    _singleton.setFirstTime(false);
    _singleton.setPage(0);
    if (!mounted) return;
    if (!_still) {
      HapticUtils.mediumImpact();
      setState(() => _leaving = true);
      await Future<void>.delayed(const Duration(milliseconds: 620));
    }
    if (mounted) widget.onComplete();
  }

  /// The fraction of the screen the cloth covers on each stage. Large text
  /// needs the room, so the cloth draws back to a strip.
  double _horizon(bool largeText, bool keyboardOpen) {
    if (_leaving || !_arrived) return 1.4;
    if (_stage == SetupStage.ready) return largeText ? 0.45 : 0.74;
    if (largeText || keyboardOpen) return 0.20;
    return switch (_stage) {
      SetupStage.welcome => 0.56,
      SetupStage.coach => 0.66,
      SetupStage.name => 0.52,
      SetupStage.focus => 0.30,
      SetupStage.rhythm => 0.38,
      SetupStage.records => 0.62,
      SetupStage.account => 0.10,
      SetupStage.ready => 0.74,
    };
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final largeText = media.textScaler.scale(10) > 13.5;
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
              horizon: _horizon(largeText, keyboardOpen),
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
                  padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
                  child: _buildStageSwitcher(),
                ),
              ),
            _buildMark(media, largeText, keyboardOpen),
          ],
        ),
      ),
    );
  }

  Widget _buildMark(MediaQueryData media, bool largeText, bool keyboardOpen) {
    final height = media.size.height;
    final top = media.padding.top;
    final compact = largeText || keyboardOpen;
    // The words and buttons of the opening stage need about 440 pixels. The
    // mark takes the middle of what is left.
    final room = height - top - 440;
    final hero = (room * 0.80).clamp(84.0, 250.0);
    // Between questions the mark waits at the upper right, level with the
    // back button.
    final (double size, double x, double y) = switch (_stage) {
      _ when !_arrived => (250, 0, height * 0.46),
      SetupStage.welcome when !largeText => (hero, 0, top + room * 0.52),
      SetupStage.ready when !largeText => (270, 0, height * 0.32),
      SetupStage.name when !compact => (190, 0, height * 0.27),
      SetupStage.account => (0, 1, top + 38),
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
            builder: (context, box) => Logo3D(
              size: box.maxWidth,
              grow: _markDraws,
              pulse: (_stage, _name, _focus.length, _speechGoal, _movementGoal),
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
          SetupStage.rhythm => _buildRhythm(),
          SetupStage.records => _buildRecords(),
          SetupStage.account => AccountScreen(
            startInSignIn: _accountSignIn,
            displayName: _name,
            paintCanvas: false,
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
    final promises = [
      (AppIcons.motionCoach, colors.movement, 'A coach that sees you move'),
      (AppIcons.medication, colors.primary, 'Every dose, right on time'),
      (AppIcons.trend, colors.speech, 'Symptoms you can see and share'),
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
              child: Text(
                'Keep moving with\nParkinson\'s.',
                style: _heroStyle(),
              ),
            ),
          ),
          const SizedBox(height: 26),
          for (var i = 0; i < promises.length; i++) ...[
            if (i > 0) const SizedBox(height: 16),
            Reveal(
              delay: Duration(milliseconds: 520 + i * 120),
              child: _PromiseRow(
                icon: promises[i].$1,
                color: promises[i].$2,
                text: promises[i].$3,
              ),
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
          child: TextButton(
            onPressed: () => _openAccount(signIn: true),
            child: const Text('I already have an account'),
          ),
        ),
      ],
    );
  }

  /// The room a picture may take above a title. Large text gets it all.
  double _pictureHeight() {
    final media = MediaQuery.of(context);
    if (media.textScaler.scale(10) > 13.5) return 0;
    return ((media.size.height - 480) * 0.92).clamp(0.0, 440.0);
  }

  Widget _buildCoach() {
    final height = _pictureHeight();
    return _buildQuestion(
      picture: height < 130 ? null : SetupCoachPreview(height: height),
      title: 'A coach that sees\nyou move',
      detail:
          'It counts each movement and tells you how to improve the next '
          'one. Your video stays on this phone.',
      actions: [
        ModernButton(text: 'Continue', onPressed: () => _goTo(SetupStage.name)),
      ],
    );
  }

  TextStyle _heroStyle() => Theme.of(context).textTheme.displayMedium!.copyWith(
    fontSize: 42,
    height: 1.05,
    letterSpacing: -1.4,
    fontWeight: FontWeight.w700,
  );

  Widget _buildQuestion({
    required String title,
    String? detail,
    Widget? picture,
    Widget? child,
    required List<Widget> actions,
  }) {
    final step = _steps.indexOf(_stage);
    return _StageFrame(
      maxWidth: _maxWidth,
      header: _SetupHeader(
        step: step,
        count: _steps.length,
        onBack: _back,
        still: _still,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (picture != null) ...[picture, const SizedBox(height: 30)],
          Reveal(
            delay: const Duration(milliseconds: 80),
            blur: 6,
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: Theme.of(context).textTheme.headlineLarge,
              ),
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 10),
            Reveal(
              delay: const Duration(milliseconds: 140),
              child: Text(
                detail,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          ],
          if (child != null) ...[const SizedBox(height: 26), child],
        ],
      ),
      actions: actions,
    );
  }

  Widget _buildName() {
    final colors = context.colors;
    final style = Theme.of(context).textTheme.headlineLarge!;
    return _buildQuestion(
      title: 'What should we call you?',
      child: Reveal(
        delay: const Duration(milliseconds: 200),
        child: TextField(
          controller: _nameController,
          focusNode: _nameFocus,
          style: style.copyWith(color: colors.primary),
          cursorWidth: 3,
          cursorRadius: const Radius.circular(2),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.givenName],
          onSubmitted: (_) => _goTo(SetupStage.focus),
          decoration: InputDecoration(
            hintText: 'First name',
            hintStyle: style.copyWith(color: colors.textTertiary),
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: colors.border, width: 1.5),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: colors.primary, width: 2.5),
            ),
          ),
        ),
      ),
      actions: [
        ModernButton(
          text: _name.isEmpty ? 'Skip for now' : 'Continue',
          isOutlined: _name.isEmpty,
          onPressed: () => _goTo(SetupStage.focus),
        ),
      ],
    );
  }

  static const List<_FocusOption> _focusOptions = [
    _FocusOption(
      CareFocus.medications,
      AppIcons.medication,
      'Taking medications on time',
    ),
    _FocusOption(
      CareFocus.symptoms,
      AppIcons.symptom,
      'Understanding my symptoms',
    ),
    _FocusOption(
      CareFocus.movement,
      AppIcons.motionCoach,
      'Moving with more confidence',
    ),
    _FocusOption(CareFocus.speech, AppIcons.speech, 'Keeping my voice strong'),
  ];

  void _toggleFocus(CareFocus focus) {
    HapticUtils.selectionClick();
    setState(() {
      if (!_focus.remove(focus)) _focus.add(focus);
    });
  }

  Widget _buildFocus() {
    return _buildQuestion(
      title: _name.isEmpty
          ? 'What would help you most?'
          : 'What would help you most, $_name?',
      detail: 'Home puts these first. Choose as many as you like.',
      child: Column(
        children: [
          for (var i = 0; i < _focusOptions.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Reveal(
              delay: Duration(milliseconds: 200 + i * 70),
              child: _ChoiceTile(
                icon: _focusOptions[i].icon,
                label: _focusOptions[i].label,
                selected: _focus.contains(_focusOptions[i].focus),
                onTap: () => _toggleFocus(_focusOptions[i].focus),
              ),
            ),
          ],
        ],
      ),
      actions: [
        ModernButton(
          text: 'Continue',
          onPressed: () => _goTo(SetupStage.rhythm),
        ),
      ],
    );
  }

  Widget _buildRhythm() {
    return _buildQuestion(
      title: 'Set a weekly rhythm',
      detail:
          'Pick a pace that feels comfortable. You can change it at any '
          'time.',
      child: Column(
        children: [
          Reveal(
            delay: const Duration(milliseconds: 200),
            child: _RhythmControl(
              icon: AppIcons.motionCoach,
              label: 'Movement',
              color: context.colors.movement,
              value: _movementGoal,
              onChanged: (value) => setState(() => _movementGoal = value),
            ),
          ),
          const SizedBox(height: 14),
          Reveal(
            delay: const Duration(milliseconds: 280),
            child: _RhythmControl(
              icon: AppIcons.speech,
              label: 'Speech',
              color: context.colors.speech,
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
    final height = _pictureHeight();
    return _buildQuestion(
      picture: height < 130 ? null : SetupRecordsVault(height: height),
      title: 'Your records stay\non this phone',
      detail: canCreateAccount
          ? 'No account, no ads, no tracking. Add an account whenever you '
                'want a backup.'
          : 'No account, no ads, no tracking.',
      actions: [
        ModernButton(
          text: 'Finish setup',
          isLoading: _saving,
          onPressed: _continueWithoutAccount,
        ),
        if (canCreateAccount)
          TextButton(
            onPressed: _saving ? null : () => _openAccount(signIn: false),
            child: const Text('Create an account'),
          ),
        const LegalConsent(),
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
              child: Text(
                _name.isEmpty ? 'You are ready.' : 'You are ready, $_name.',
                style: _heroStyle().copyWith(fontSize: 40),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Reveal(
            delay: const Duration(milliseconds: 420),
            child: Text(
              'Home shows the next thing to do each day.',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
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
          child: TextButton(
            onPressed: () => unawaited(_finish(showTour: true)),
            child: const Text('Show me around first'),
          ),
        ),
      ],
    );
  }
}

/// The layout of one stage: an optional header, a body that rests just
/// above the actions, and actions pinned in reach of a thumb. The body
/// scrolls when large text needs more room.
class _StageFrame extends StatelessWidget {
  final double maxWidth;
  final Widget? header;
  final Widget body;
  final List<Widget> actions;

  const _StageFrame({
    required this.maxWidth,
    required this.body,
    required this.actions,
    this.header,
  });

  @override
  Widget build(BuildContext context) {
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
                  builder: (context, box) => SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.gutter,
                    ),
                    reverse: true,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [body, const SizedBox(height: 28)],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.gutter,
                  0,
                  AppSpace.gutter,
                  12,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(height: 6),
                      actions[i],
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
                            // Navy and white keep the count readable over
                            // any fold of the cloth.
                            color: i <= step
                                ? colors.textPrimary
                                : colors.surface.withValues(alpha: 0.62),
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

@immutable
class _FocusOption {
  final CareFocus focus;
  final IconData icon;
  final String label;

  const _FocusOption(this.focus, this.icon, this.label);
}

/// A large choice that fills with blue when selected.
class _ChoiceTile extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ChoiceTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_ChoiceTile> createState() => _ChoiceTileState();
}

class _ChoiceTileState extends State<_ChoiceTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    final duration = still ? Duration.zero : const Duration(milliseconds: 220);
    final foreground = widget.selected
        ? colors.textOnPrimary
        : colors.textPrimary;

    return Semantics(
      button: true,
      checked: widget.selected,
      label: widget.label,
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: AnimatedScale(
          scale: _pressed && !still ? 0.975 : 1,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              color: widget.selected ? colors.primary : colors.surface,
              borderRadius: BorderRadius.circular(22),
              boxShadow: surfaceShadow(context),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: widget.onTap,
                onHighlightChanged: (value) => setState(() => _pressed = value),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 68),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          widget.icon,
                          size: 24,
                          color: widget.selected ? foreground : colors.primary,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            widget.label,
                            style: Theme.of(context).textTheme.bodyLarge
                                ?.copyWith(
                                  color: foreground,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        AnimatedSwitcher(
                          duration: duration,
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(scale: animation, child: child),
                          child: Icon(
                            widget.selected
                                ? AppIcons.checkCircle
                                : AppIcons.circle,
                            key: ValueKey<bool>(widget.selected),
                            size: 26,
                            color: widget.selected ? foreground : colors.border,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sets how many days a week to practice. Seven bars show the week, and
/// each step of the count lights one more.
class _RhythmControl extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final int value;
  final ValueChanged<int> onChanged;

  const _RhythmControl({
    required this.icon,
    required this.label,
    required this.color,
    required this.value,
    required this.onChanged,
  });

  void _change(int delta) {
    final next = (value + delta).clamp(0, 7);
    if (next == value) {
      HapticUtils.error();
      return;
    }
    HapticUtils.selectionClick();
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final times = switch (value) {
      0 => 'No goal',
      1 => 'Once a week',
      2 => 'Twice a week',
      7 => 'Every day',
      _ => '$value times a week',
    };

    Widget step(IconData icon, String tooltip, int delta) => IconButton(
      onPressed: () => _change(delta),
      tooltip: tooltip,
      icon: Icon(icon, size: 22),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(AppSpace.control),
        backgroundColor: colors.surfaceVariant,
        foregroundColor: colors.textPrimary,
      ),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 14, 20),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(26),
        boxShadow: surfaceShadow(context),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  label: '$label, $times',
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: textTheme.titleLarge),
                        const SizedBox(height: 3),
                        Text(
                          times,
                          style: textTheme.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              step(AppIcons.remove, 'Fewer $label sessions', -1),
              const SizedBox(width: 10),
              step(AppIcons.add, 'More $label sessions', 1),
            ],
          ),
          const SizedBox(height: 16),
          ExcludeSemantics(
            child: Row(
              children: [
                for (var day = 0; day < 7; day++) ...[
                  if (day > 0) const SizedBox(width: 6),
                  Expanded(
                    child: AnimatedContainer(
                      duration: still
                          ? Duration.zero
                          : Duration(milliseconds: 260 + day * 30),
                      curve: Curves.easeOutBack,
                      height: day < value ? 12 : 8,
                      decoration: BoxDecoration(
                        color: day < value ? color : colors.divider,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PromiseRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _PromiseRow({
    required this.icon,
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 24, color: color),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            text,
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
