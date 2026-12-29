import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show kAppTopBarHeight;
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
import 'motion_coach_layout.dart' show motionContentMaxWidth, motionStageBlue;
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_report_launcher.dart';
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';

/// One exercise: how it looks, how to set up, what is measured, and two ways
/// to get feedback. The camera is the main one, and a video is the other.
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
        (media.size.height * (usesLargeText(context) ? 0.28 : 0.38)).clamp(
          200.0,
          560.0,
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
    final last = _history.lastResultFor(_exercise.exerciseId);
    final reference = _reference;
    final hasClip = _exercise.demoVideoAsset != null;
    final largeText = usesLargeText(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasClip && !largeText) ...[
          const SourceCredit(motionClipSource),
          const SizedBox(height: AppSpace.s4),
        ],
        Semantics(
          header: true,
          child: Text(_exercise.shortTitle, style: text.headlineLarge),
        ),
        const SizedBox(height: AppSpace.s1),
        MetadataLine(_exercise.facts),
        const SizedBox(height: AppSpace.s4),
        Text(_exercise.instructions, style: text.bodyLarge),
        if (last != null) ...[
          const SizedBox(height: AppSpace.s3),
          Text(
            'Previous movement match score: ${last.score.round()}/100',
            style: text.titleSmall,
          ),
        ],
        const SizedBox(height: AppSpace.section),
        const SectionHeading(title: 'Before you start'),
        const SizedBox(height: AppSpace.heading),
        Text(
          'You need ${_exercise.equipment} and a place where your phone can '
          'stand safely.',
          style: text.bodyLarge,
        ),
        const SizedBox(height: AppSpace.s2),
        Text(
          _exercise.posture == MotionExercisePosture.standing
              ? '${_exercise.setupHint} Keep a hand near something stable, '
                    'and ask someone to stay close if you feel unsteady.'
              : _exercise.setupHint,
          style: text.bodyLarge,
        ),
        const SizedBox(height: AppSpace.section),
        const SectionHeading(title: 'What Motion Coach measures'),
        const SizedBox(height: AppSpace.heading),
        for (final measure in _measures) _Measure(text: measure),
        const SizedBox(height: AppSpace.s1),
        Text(
          'The movement match score shows how closely your movement matches '
          'the reference movement, from 0 to 100. It is not a medical '
          'assessment.',
          style: text.bodyMedium,
        ),
        if (reference != null) ...[
          const SizedBox(height: AppSpace.s3),
          Text(
            reference.isMeasured
                ? 'The reference movement was measured from a video of an '
                      'instructor.'
                : 'The reference movement comes from a movement model, which '
                      'is less precise than measurements of an instructor.',
            style: text.bodyMedium,
          ),
        ],
        const SizedBox(height: AppSpace.section),
        const SectionHeading(title: 'Without the camera'),
        const SizedBox(height: AppSpace.heading),
        Text(
          'Follow the demonstration at the top of this page at your own pace. '
          'Motion Coach then counts no repetitions and saves no results.',
          style: text.bodyLarge,
        ),
        // At large sizes the credit would push the name out of view.
        if (hasClip && largeText) ...[
          const SizedBox(height: AppSpace.s6),
          const SourceCredit(motionClipSource),
        ],
        // The video button leaves the bottom bar to the main one.
        if (largeText) ...[
          const SizedBox(height: AppSpace.s6),
          Center(child: _videoButton()),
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
    final available = motionCoachAvailable;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (available)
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
        else
          Text(
            'Camera sessions are currently unavailable.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        if (!usesLargeText(context)) ...[
          const SizedBox(height: AppSpace.s1),
          _videoButton(),
        ],
      ],
    );
  }

  Widget _videoButton() => TextActionButton(
    text: 'Analyze a video instead',
    onPressed: motionCoachAvailable && !_busy
        ? () => _leaveFor(
            () => pickVideoForReport(
              context,
              _exercise,
              library: _library,
              history: _history,
            ),
          )
        : null,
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
