import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../legal/legal_acceptance.dart';
import '../legal/legal_consent.dart';
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../profile/care_focus_view.dart'
    show careFocusWords, focusEffect, focusQuestion;
import '../services/care_focus.dart';
import '../services/cloud_backend_service.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart' show kAppTopBarHeight, scaledIconSize;
import '../widgets/choice_tile.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/logo_3d.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/silk.dart';
import 'account_screen.dart';
import 'setup_records_vault.dart';

/// The stages of setup, in order. [account] is a side path from [welcome]
/// and [records].
enum SetupStage { welcome, focus, records, account }

/// First launch: a welcome, one question that may stay unanswered, and a choice
/// between an account and none. Everything else is asked where it is used.
///
/// The opening is one sequence. The mark draws itself, the silk spreads out
/// from it, and the words arrive. The same cloth and mark then stay on screen
/// for the whole flow: each stage rearranges the cloth, and the mark spins
/// when the answer changes.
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
    SetupStage.welcome,
    SetupStage.focus,
    SetupStage.records,
  ];

  final _singleton = Singleton();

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

  static const double _headerMark = 64;

  /// True while the cloth covers the screen on the way to Home.
  bool _leaving = false;

  /// The answer, which is saved only after the person agrees.
  CareFocus? _focus;

  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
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
    if (_saving || _leaving) return;
    switch (_stage) {
      case SetupStage.welcome:
        break;
      case SetupStage.focus:
        _goTo(SetupStage.welcome, forward: false);
      case SetupStage.records:
        _goTo(SetupStage.focus, forward: false);
      case SetupStage.account:
        _goTo(_accountReturn, forward: false);
    }
  }

  void _openAccount({required bool signIn}) {
    _accountReturn = _stage;
    _accountSignIn = signIn;
    _goTo(SetupStage.account);
  }

  /// Opens the account stage for a link from an email that arrives on another
  /// stage. The answer given so far belongs to the account.
  void _onAccountLink() {
    final link = _singleton.accountLink.value;
    if (!mounted || link == null || _leaving || AccountScreen.isOpen) return;
    _accountReturn = _stage == SetupStage.welcome
        ? SetupStage.welcome
        : SetupStage.records;
    _accountSignIn = link is ExpiredLink;
    _goTo(SetupStage.account);
  }

  /// Starts this person without weekly goals, which Practice offers, and with
  /// the [focus] that they chose.
  Future<void> _saveAnswers(CareFocus? focus) async {
    unawaited(_singleton.setTherapyGoals(weeklySpeech: 0, weeklyPhysical: 0));
    await CareFocusStore.shared.save({?focus}, first: focus);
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
    final saved = await _singleton.createLocalOnlyUser(
      displayName: _singleton.hasPersonalName ? _singleton.name : '',
    );
    if (saved) await _saveAnswers(_focus);
    if (!mounted) return;
    if (!saved) {
      setState(() => _saving = false);
      HapticUtils.error();
      showAppMessage(context, "Couldn't save your setup. Try again.");
      return;
    }
    HapticUtils.success();
    await _finish();
  }

  Future<void> _onAccountReady() async {
    if (_accountReturn == SetupStage.records) {
      await _saveAnswers(_focus);
    } else {
      // A returning person already had a focus and goals. Neither is in the
      // account, so Home asks for them again.
      unawaited(_singleton.setTherapyGoals(weeklySpeech: 0, weeklyPhysical: 0));
      unawaited(CareFocusStore.shared.setAsksAgain(true));
    }
    await _finish();
  }

  /// Leaves for Home. The cloth covers the screen on the way.
  Future<void> _finish() async {
    if (_leaving) return;
    _singleton.setFirstTime(false);
    _singleton.setPage(AppTab.home);
    if (!mounted) return;
    if (!_still) {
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
      SetupStage.welcome when _heroSize(media) == 0 => 0.16,
      // A little past the mark, so the cloth ends above the words.
      SetupStage.welcome => _markRoom(media) / media.size.height + 0.17,
      SetupStage.records when _recordsPicture > 0 => 0.54,
      SetupStage.focus || SetupStage.records => 0.18,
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
              calm: 0.2,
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

  /// The height above the words of the welcome. With the buttons they need about
  /// [_welcomeWords] pixels at the ordinary text size.
  double _markRoom(MediaQueryData media) =>
      media.size.height - media.padding.top - _welcomeWords * _growth;

  static const double _welcomeWords = 540;

  /// The size of the mark above the words of the welcome. It is 0 when the words
  /// need the room.
  double _heroSize(MediaQueryData media) {
    final size = _markRoom(media) * 0.80;
    if (usesLargeText(context) || size < 76) return 0;
    return math.min(size, 250);
  }

  Widget _buildMark(MediaQueryData media, bool largeText) {
    final height = media.size.height;
    final top = media.padding.top;
    final bar = top + kAppTopBarHeight / 2;
    final room = _markRoom(media);
    final hero = _heroSize(media);
    // The question is the main thing on its stage, so the mark is small there and
    // sits at the upper right, level with the back button.
    final (double size, double x, double y) = switch (_stage) {
      _ when !_arrived => (250, 0, height * 0.46),
      SetupStage.welcome when hero > 0 => (hero, 0, top + room * 0.52),
      // Without room above them, the words start at the top of this stage.
      SetupStage.account || SetupStage.welcome => (0, 1, bar),
      _ => (_headerMark, 0.94, bar),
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
                pulse: (_stage, _focus),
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
          SetupStage.focus => _buildFocus(),
          SetupStage.records => _buildRecords(),
          SetupStage.account => AccountScreen(
            startInSignIn: _accountSignIn,
            onBack: _back,
            onComplete: _onAccountReady,
          ),
        },
      ),
    );
  }

  Widget _buildWelcome() {
    final colors = context.colors;
    final lines = [
      if (motionCoachAvailable)
        const _IconLine(
          icon: AppIcons.motionCoach,
          title: 'Exercise with Motion Coach',
          detail:
              'It counts repetitions and gives feedback through your camera.',
        ),
      _IconLine(
        icon: AppIcons.medication,
        color: colors.medication,
        title: 'Track your medications and symptoms',
      ),
      _IconLine(
        icon: AppIcons.video,
        color: colors.movement,
        title: 'Follow movement and speech videos',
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
              "A little more support for everyday life with Parkinson's. No "
              'account required.',
              style: _descriptionStyle(),
            ),
          ),
          const SizedBox(height: AppSpace.s6),
          for (final (index, line) in lines.indexed) ...[
            if (index > 0) const SizedBox(height: AppSpace.s4),
            Reveal(
              delay: Duration(milliseconds: 560 + index * 120),
              child: line,
            ),
          ],
        ],
      ),
      actions: [
        Reveal(
          delay: const Duration(milliseconds: 960),
          child: ModernButton(
            text: 'Get started',
            onPressed: () => _goTo(SetupStage.focus),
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

  double get _recordsPicture =>
      _pictureHeight(reserved: _singleton.isCloudConfigured ? 715 : 645);

  /// A stage with its place in the setup. With [leadsWithControl] large text
  /// puts [child] before [detail], which can fill the screen there.
  Widget _buildQuestion({
    required String title,
    required String detail,
    required Widget child,
    required List<Widget> actions,
    Widget? picture,
    bool leadsWithControl = false,
  }) {
    final leads = leadsWithControl && usesLargeText(context);
    final explanation = Reveal(
      delay: const Duration(milliseconds: 140),
      child: WholeWordText(detail, style: _descriptionStyle()),
    );
    final control = Reveal(
      delay: const Duration(milliseconds: 200),
      child: child,
    );
    return _StageFrame(
      maxWidth: _maxWidth,
      restsOnActions: picture != null,
      header: _SetupHeader(
        step: _steps.indexOf(_stage),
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
          SizedBox(height: leads ? AppSpace.s4 : AppSpace.s2),
          leads ? control : explanation,
          SizedBox(height: leads ? AppSpace.s4 : AppSpace.s6),
          leads ? explanation : control,
        ],
      ),
      actions: actions,
    );
  }

  Widget _buildFocus() {
    final hasChoice = _focus != null;
    final large = usesLargeText(context);
    final next = ModernButton(
      text: 'Continue',
      onPressed: () => _goTo(SetupStage.records),
    );
    final skip = TextActionButton(
      text: 'Skip for now',
      onPressed: () {
        setState(() => _focus = null);
        _goTo(SetupStage.records);
      },
    );
    return _buildQuestion(
      title: focusQuestion,
      detail: '$focusEffect You can change this later.',
      leadsWithControl: true,
      child: ChoiceGrid(
        columns: 2,
        minCellWidth: 130,
        children: [
          for (final focus in CareFocus.values)
            ChoiceTile(
              label: careFocusWords(focus).label,
              icon: careFocusWords(focus).icon,
              selected: focus == _focus,
              onTap: () {
                HapticUtils.selectionClick();
                setState(() => _focus = focus);
              },
            ),
        ],
      ),
      actions: large
          // Large text has no room for an empty place.
          ? [hasChoice ? next : skip]
          : [
              // The place of the button is there from the start, so nothing
              // moves under the finger that chooses.
              ExcludeFocus(
                excluding: !hasChoice,
                child: IgnorePointer(
                  ignoring: !hasChoice,
                  child: AnimatedOpacity(
                    opacity: hasChoice ? 1 : 0,
                    duration: _still ? Duration.zero : AppMotion.standard,
                    child: next,
                  ),
                ),
              ),
              skip,
            ],
    );
  }

  Widget _buildRecords() {
    final canCreateAccount = _singleton.isCloudConfigured;
    final height = _recordsPicture;
    return _buildQuestion(
      picture: height == 0 ? null : SetupRecordsVault(height: height),
      title: canCreateAccount
          ? 'Would you like an account?'
          : 'Your records stay on this device',
      detail: canCreateAccount
          ? 'You can use ParkiWell without one. Your records are encrypted and '
                'stored on this device, and an account also backs them up '
                'online. You can create one later.'
          : 'Your records are encrypted and stored only on this device. To '
                'keep a copy somewhere else, export a backup file from '
                'Profile.',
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
}

/// The layout of one stage: an optional header, a body that scrolls when it
/// needs more room, and actions pinned in reach of a thumb.
class _StageFrame extends StatelessWidget {
  final double maxWidth;
  final Widget? header;
  final Widget body;
  final List<Widget> actions;

  /// Places the body just above the actions, for a stage with a picture or
  /// the mark in the space above. Other stages start under the header.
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
  final Widget child;

  const _BottomFade({required this.child});

  @override
  Widget build(BuildContext context) {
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
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SizedBox(
        height: kAppTopBarHeight,
        child: Row(
          children: [
            GlassIconButton(
              icon: AppIcons.back,
              tooltip: 'Back',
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
            const SizedBox(width: 72),
          ],
        ),
      ),
    );
  }
}

/// One thing that the app offers.
class _IconLine extends StatelessWidget {
  const _IconLine({
    required this.icon,
    required this.title,
    this.detail,
    this.color,
  });

  final IconData icon;
  final String title;
  final String? detail;

  /// Null for the color of the app itself.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final detail = this.detail;
    return Row(
      crossAxisAlignment: detail != null || usesLargeText(context)
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Icon(
          icon,
          size: scaledIconSize(context, 24),
          color: color ?? context.colors.primary,
        ),
        const SizedBox(width: AppSpace.s3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WholeWordText(title, style: textTheme.titleSmall),
              if (detail != null)
                WholeWordText(detail, style: textTheme.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}
