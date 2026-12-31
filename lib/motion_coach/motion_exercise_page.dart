import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show GroupedRow, GroupedSection;
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
import 'figure/motion_figure_player.dart';
import 'motion_coach_layout.dart' show motionContentMaxWidth, motionStageBlue;
import 'motion_cue_speaker.dart';
import 'motion_disclosure.dart';
import 'motion_exercise_catalog.dart';
import 'motion_exercise_instructions.dart';
import 'motion_feedback_copy.dart' show phonePlace, suggestionOf;
import 'motion_instructor_clip.dart';
import 'motion_manual_page.dart';
import 'motion_reference_library.dart';
import 'motion_report_launcher.dart';
import 'motion_score.dart' show sessionTimeLabel;
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';

/// One exercise: how it looks, how to do it, what it takes, and how to start.
///
/// The camera is the main way, and the exercise can also be done without it.
/// Nothing on this page starts or continues by itself except the figure. The
/// last session, what is measured, the analysis of a video, and the clip of an
/// instructor follow.
class MotionExercisePage extends StatefulWidget {
  const MotionExercisePage({
    super.key,
    required this.exercise,
    this.library,
    this.history,
    this.speaker,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary? library;
  final MotionSessionHistory? history;

  /// Replaces the voice of the instructions in tests.
  final MotionCueSpeaker? speaker;

  @override
  State<MotionExercisePage> createState() => _MotionExercisePageState();
}

class _MotionExercisePageState extends State<MotionExercisePage> {
  late final MotionReferenceLibrary _library =
      widget.library ?? MotionReferenceLibrary.shared;
  late final MotionSessionHistory _history =
      widget.history ?? MotionSessionHistory.shared;
  final ScrollController _scroll = ScrollController();
  ReferenceMotion? _reference;
  bool _busy = false;

  MotionExerciseDefinition get _exercise => widget.exercise;

  @override
  void initState() {
    super.initState();
    unawaited(_loadReference());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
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

  /// Runs [open] with the figure, the voice, and the clip stopped, so nothing
  /// moves, speaks, or decodes under the camera or a picker.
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
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: context.colors.background,
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                SingleChildScrollView(
                  controller: _scroll,
                  child: Column(
                    children: [
                      _stage(context),
                      Center(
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
                    ],
                  ),
                ),
                _bar(context),
              ],
            ),
          ),
          ActionDock(maxWidth: motionContentMaxWidth, child: _actions()),
        ],
      ),
    ),
  );

  static const BorderRadius _lowerCorners = BorderRadius.vertical(
    bottom: Radius.circular(AppRadius.hero),
  );

  /// The demonstration, which begins under the clock and scrolls away.
  Widget _stage(BuildContext context) {
    final media = MediaQuery.of(context);
    // The two still pictures of Reduce Motion reach under the back button.
    final belowButton = media.disableAnimations ? AppSpace.target : 0.0;
    return ClipRRect(
      borderRadius: _lowerCorners,
      child: ColoredBox(
        color: motionStageBlue,
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: EdgeInsets.only(
              top: media.padding.top + AppSpace.s2 + belowButton,
            ),
            child: MotionFigurePlayer(
              exercise: _exercise,
              maxHeight:
                  (media.size.height * (usesLargeText(context) ? 0.24 : 0.28) -
                          belowButton / 2)
                      .clamp(150.0, 420.0),
              playing: !_busy,
              coveredCorner: AppSpace.target,
            ),
          ),
        ),
      ),
    );
  }

  /// The way back, which stays in reach. Its ground has the color of the stage
  /// and appears with the first scroll, so the clock never lies on text.
  Widget _bar(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: 0,
    child: ListenableBuilder(
      listenable: _scroll,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: _scroll.hasClients && _scroll.offset > 0
              ? motionStageBlue
              : null,
          borderRadius: _lowerCorners,
        ),
        child: child,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpace.s4,
          MediaQuery.paddingOf(context).top + AppSpace.s2,
          AppSpace.s4,
          AppSpace.s2,
        ),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: GlassIconButton(
            icon: AppIcons.back,
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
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
        if (_exercise.viewNote case final note?) ...[
          Text(note, style: text.bodyMedium),
          const SizedBox(height: AppSpace.s3),
        ],
        Semantics(
          header: true,
          child: WholeWordText(_exercise.shortTitle, style: text.headlineLarge),
        ),
        const SizedBox(height: AppSpace.s1),
        // The list below names the chair.
        MetadataLine([
          _exercise.postureLabel,
          _exercise.rowFacts.first,
        ], style: text.bodyMedium),
        const SizedBox(height: AppSpace.s4),
        // Two buttons of this size at the bottom would cover half of a small
        // screen. This one stands before the text, which is several screens
        // long there.
        if (!_docksBoth) ...[
          _withoutCamera(),
          const SizedBox(height: AppSpace.s6),
        ],
        MotionExerciseText(exercise: _exercise),
        const SizedBox(height: AppSpace.s2),
        Text(motionStopAdvice, style: text.bodyLarge),
        const SizedBox(height: AppSpace.s1),
        MotionListenButton(
          exercise: _exercise,
          isEnabled: !_busy,
          speaker: widget.speaker,
        ),
        gap,
        const SectionHeading(title: "What you'll need"),
        const SizedBox(height: AppSpace.heading),
        _BulletList([
          '${_exercise.equipment.phrase[0].toUpperCase()}'
              '${_exercise.equipment.phrase.substring(1)}',
          if (_exercise.isMeasurable) 'A safe place to set up your phone',
        ]),
        if (_exercise.posture == MotionExercisePosture.standing) ...[
          const SizedBox(height: AppSpace.s3),
          Text(
            'Keep a hand near something stable, and ask someone to stay close '
            'if you feel unsteady.',
            style: text.bodyLarge,
          ),
        ],
        gap,
        SectionHeading(
          title: _exercise.isMeasurable
              ? 'With the camera'
              : 'Without the camera',
        ),
        const SizedBox(height: AppSpace.heading),
        if (_exercise.isMeasurable) ...[
          Text(phonePlace(_exercise), style: text.bodyLarge),
          const SizedBox(height: AppSpace.s2),
          Text(_exercise.framing!, style: text.bodyLarge),
          const SizedBox(height: AppSpace.s2),
          Text(_exercise.setupHint, style: text.bodyLarge),
        ] else
          Text(
            "Motion Coach can't follow this exercise with the camera, so it "
            "won't count repetitions.",
            style: text.bodyLarge,
          ),
        gap,
        ListenableBuilder(
          listenable: _history,
          builder: (context, _) => GroupedSection(
            children: [
              if (_history.lastPracticeOf(_exercise.exerciseId)
                  case final last?)
                GroupedRow(
                  title: 'Last time',
                  subtitle: [
                    '${counted(last.repetitions, 'repetition')}, '
                        '${sessionTimeLabel(context, last.completedAt)}',
                    ?suggestionOf(last.record),
                  ].join('\n'),
                ),
              if (_exercise.isMeasurable) ...[
                MotionDisclosure.titled(
                  'What Motion Coach measures and keeps',
                  child: _measured(context),
                ),
                GroupedRow(
                  title: 'Analyze a video',
                  subtitle: 'Choose a video of yourself doing this exercise',
                  onTap: motionCoachAvailable && !_busy ? _analyzeVideo : null,
                ),
              ],
              if (_exercise.demoVideoAsset != null)
                MotionDisclosure.titled(
                  'Watch an instructor',
                  child: MotionInstructorClip(
                    exercise: _exercise,
                    playing: !_busy,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _measured(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final reference = _reference;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BulletList(_measures),
        const SizedBox(height: AppSpace.s3),
        Text(
          'Motion Coach processes the camera images on your device, then '
          'discards them. It also records a temporary video for your report, '
          'and deletes the video when you close the report.',
          style: text.bodyMedium,
        ),
        if (hasMeasuredReference(_exercise.exerciseId)) ...[
          const SizedBox(height: AppSpace.s3),
          Text(
            'The match score shows how closely your movements matched the '
            'guide, from 0 to 100. It is not a medical assessment.',
            style: text.bodyMedium,
          ),
        ],
        if (reference != null) ...[
          const SizedBox(height: AppSpace.s2),
          Text(
            reference.isMeasured
                ? 'Motion Coach compares your movements with a video '
                      'demonstration of the exercise.'
                : 'Motion Coach compares your movements with an estimated '
                      'guide for this exercise, so your results are '
                      'approximate.',
            style: text.bodyMedium,
          ),
        ],
      ],
    );
  }

  /// What the engine measures in this exercise, in the order it matters.
  List<String> get _measures => [
    'Range of motion compared with the guide',
    switch (_exercise.engineSpec.laterality) {
      ExerciseLaterality.bilateralSync =>
        'How similar your left and right sides are',
      ExerciseLaterality.alternating =>
        'Whether you switch sides with each repetition',
      ExerciseLaterality.none =>
        'Whether you return to the starting position each time',
    },
    'Pace and smoothness',
  ];

  bool get _usesCamera => motionCoachAvailable && _exercise.isMeasurable;

  /// Whether both ways to start are at the bottom of the screen.
  bool get _docksBoth => !_usesCamera || !usesLargeText(context);

  Widget _withoutCamera() => ModernButton(
    text: 'Practice without the camera',
    isOutlined: _usesCamera,
    onPressed: _openManual,
  );

  Widget _actions() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_usesCamera)
        ModernButton(
          text: 'Start with the camera',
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
          "Camera sessions aren't available right now.",
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      if (_docksBoth) ...[
        if (_exercise.isMeasurable) const SizedBox(height: AppSpace.s2),
        _withoutCamera(),
      ],
    ],
  );

  void _openManual() => unawaited(
    _leaveFor(
      () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MotionManualPage(exercise: _exercise),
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

class _BulletList extends StatelessWidget {
  const _BulletList(this.items);

  final List<String> items;

  static const double _dot = 9;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge!;
    final line =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, item) in items.indexed) ...[
          if (index > 0) const SizedBox(height: AppSpace.s3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: (line - _dot) / 2),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.colors.movement,
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: _dot),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(child: Text(item, style: style)),
            ],
          ),
        ],
      ],
    );
  }
}
