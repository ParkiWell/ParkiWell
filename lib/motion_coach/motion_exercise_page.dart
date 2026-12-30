import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart'
    show GroupedRow, GroupedSection, kAppTopBarHeight;
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
import 'motion_coach_layout.dart' show motionContentMaxWidth, motionStageBlue;
import 'motion_disclosure.dart';
import 'motion_exercise_catalog.dart';
import 'motion_feedback_copy.dart';
import 'motion_manual_page.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_report_launcher.dart';
import 'motion_score.dart' show sessionTimeLabel;
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';

/// One exercise: what it is, how it looks, how to set up, and how to start.
///
/// The camera is the main way, and the exercise can also be done without it.
/// The last session, what is measured, and the analysis of a video follow.
class MotionExercisePage extends StatefulWidget {
  const MotionExercisePage({
    super.key,
    required this.exercise,
    this.library,
    this.history,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary? library;
  final MotionSessionHistory? history;

  @override
  State<MotionExercisePage> createState() => _MotionExercisePageState();
}

class _MotionExercisePageState extends State<MotionExercisePage> {
  late final MotionReferenceLibrary _library =
      widget.library ?? MotionReferenceLibrary.shared;
  late final MotionSessionHistory _history =
      widget.history ?? MotionSessionHistory.shared;
  ReferenceMotion? _reference;
  bool _busy = false;

  MotionExerciseDefinition get _exercise => widget.exercise;

  @override
  void initState() {
    super.initState();
    unawaited(_loadReference());
  }

  Future<void> _loadReference() async {
    try {
      final template = await _library.templateFor(_exercise.exerciseId);
      final reference = ReferenceMotion.fromTemplate(template);
      if (mounted) setState(() => _reference = reference);
    } on Object catch (error, stackTrace) {
      AppLogger().warning(
        'Reference for ${_exercise.exerciseId} failed to load',
        error,
        stackTrace,
      );
    }
  }

  /// Runs [open] with the demonstration stopped, so no video decodes under
  /// the camera or a picker.
  Future<void> _leaveFor(Future<void> Function() open) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await open();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final heroHeight =
        (media.size.height * (usesLargeText(context) ? 0.24 : 0.28)).clamp(
          180.0,
          420.0,
        );
    final bottom = math.max(media.viewPadding.bottom, 16.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: context.colors.background,
        body: Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  _hero(heroHeight, media.padding.top),
                  SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: motionContentMaxWidth,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpace.gutter,
                            AppSpace.s3,
                            AppSpace.gutter,
                            AppSpace.s6,
                          ),
                          child: _details(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpace.gutter,
                8,
                AppSpace.gutter,
                bottom,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: motionContentMaxWidth,
                ),
                child: _actions(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The picture, which scrolls down to a bar that keeps the way back in
  /// reach and the text clear of the clock.
  Widget _hero(double height, double topInset) => SliverAppBar(
    pinned: true,
    automaticallyImplyLeading: false,
    expandedHeight: height - topInset,
    toolbarHeight: kAppTopBarHeight,
    backgroundColor: motionStageBlue,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
    systemOverlayStyle: SystemUiOverlayStyle.light,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        bottom: Radius.circular(AppRadius.hero),
      ),
    ),
    titleSpacing: AppSpace.s4,
    title: Align(
      alignment: Alignment.centerLeft,
      child: GlassIconButton(
        icon: AppIcons.back,
        tooltip: 'Back',
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    ),
    flexibleSpace: FlexibleSpaceBar(
      background: Semantics(
        image: true,
        label: 'Demonstration of ${_exercise.shortTitle}',
        child: Padding(
          // A figure needs space around it. A clip fills the picture.
          padding: _exercise.demoVideoAsset == null
              ? EdgeInsets.only(top: topInset + 8, bottom: 8)
              : EdgeInsets.zero,
          child: MotionReferenceView(
            exercise: _exercise,
            library: _library,
            playing: !_busy,
          ),
        ),
      ),
    ),
  );

  Widget _details(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const gap = SizedBox(height: AppSpace.section);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: WholeWordText(_exercise.shortTitle, style: text.headlineLarge),
        ),
        const SizedBox(height: AppSpace.s1),
        MetadataLine([
          _exercise.postureLabel,
          ..._exercise.rowFacts,
        ], style: text.bodyLarge),
        const SizedBox(height: AppSpace.s4),
        Text(_exercise.instructions, style: text.bodyLarge),
        gap,
        const SectionHeading(title: 'Set up'),
        const SizedBox(height: AppSpace.heading),
        for (final (index, line) in _setup.indexed) ...[
          if (index > 0) const SizedBox(height: AppSpace.s2),
          Text(line, style: text.bodyLarge),
        ],
        gap,
        ListenableBuilder(
          listenable: _history,
          builder: (context, _) => GroupedSection(
            children: [
              if (_history.lastPracticeOf(_exercise.exerciseId)
                  case final last?)
                GroupedRow(
                  title: 'Last time',
                  subtitle:
                      '${last.repetitions} '
                      '${last.repetitions == 1 ? 'repetition' : 'repetitions'}, '
                      '${sessionTimeLabel(context, last.completedAt)}',
                ),
              if (_exercise.isMeasurable) ...[
                MotionDisclosure.titled(
                  'What Motion Coach measures',
                  child: _measured(context),
                ),
                GroupedRow(
                  title: 'Analyze a video',
                  subtitle: 'Use a video of yourself doing this exercise',
                  onTap: motionCoachAvailable && !_busy ? _analyzeVideo : null,
                ),
              ],
              if (_exercise.demoVideoAsset != null)
                MotionDisclosure.titled(
                  'About the demonstration',
                  child: const SourceCredit(motionClipSource),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// What the person needs, where to put the phone, and what it has to see.
  List<String> get _setup => [
    if (_exercise.isMeasurable) ...[
      'You need ${_exercise.equipment} and a place where your phone can stand '
          'safely.',
      _exercise.setupHint,
      'The camera needs to see you from ${partsInView(_exercise)}.',
    ] else
      'You need ${_exercise.equipment}. The camera cannot measure this '
          'exercise.',
    if (_exercise.posture == MotionExercisePosture.standing)
      'Keep a hand near something stable, and ask someone to stay close if you '
          'feel unsteady.',
  ];

  Widget _measured(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final reference = _reference;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final measure in _measures) _Measure(text: measure),
        if (hasMeasuredReference(_exercise.exerciseId))
          Text(
            'The movement match score shows how closely your movement matches '
            'the reference movement, from 0 to 100. It is not a medical '
            'assessment.',
            style: text.bodyMedium,
          ),
        if (reference != null) ...[
          const SizedBox(height: AppSpace.s2),
          Text(
            reference.isMeasured
                ? 'The reference movement was measured from a video of an '
                      'instructor.'
                : 'The reference movement for this exercise is an estimate, '
                      'so your results are approximate.',
            style: text.bodyMedium,
          ),
        ],
      ],
    );
  }

  /// What the engine measures in this exercise, in the order it matters.
  List<String> get _measures => [
    'Range of motion compared with the reference movement',
    switch (_exercise.engineSpec.laterality) {
      ExerciseLaterality.bilateralSync =>
        'Similarity between your left and right sides',
      ExerciseLaterality.alternating => 'Switching sides with each repetition',
      ExerciseLaterality.none =>
        'Return to the starting position after each repetition',
    },
    'Movement pace and smoothness',
  ];

  Widget _actions() {
    final usesCamera = motionCoachAvailable && _exercise.isMeasurable;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (usesCamera)
          ModernButton(
            text: 'Start exercise',
            onPressed: () => _leaveFor(
              () => startMotionExercise(
                context,
                _exercise,
                library: _library,
                history: _history,
              ),
            ),
          )
        else if (_exercise.isMeasurable)
          Text(
            'Camera sessions are currently unavailable.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        const SizedBox(height: AppSpace.s1),
        if (usesCamera)
          TextActionButton(
            text: 'Do it without the camera',
            onPressed: _busy ? null : _openManual,
          )
        else
          ModernButton(
            text: 'Do it without the camera',
            onPressed: _openManual,
          ),
      ],
    );
  }

  void _openManual() => unawaited(
    _leaveFor(
      () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              MotionManualPage(exercise: _exercise, library: _library),
        ),
      ),
    ),
  );

  void _analyzeVideo() => unawaited(
    _leaveFor(
      () => pickVideoForReport(
        context,
        _exercise,
        library: _library,
        history: _history,
      ),
    ),
  );
}

class _Measure extends StatelessWidget {
  const _Measure({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 9),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.colors.movement,
              shape: BoxShape.circle,
            ),
            child: const SizedBox.square(dimension: 9),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
        ),
      ],
    ),
  );
}
