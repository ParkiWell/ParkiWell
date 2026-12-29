import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
import 'motion_coach_layout.dart' show motionContentMaxWidth;
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_report_launcher.dart';
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';

/// One exercise: how it looks, what the coach will watch, and two ways to
/// get feedback. The camera is the main one, and a saved video is the other.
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
    final largeText = media.textScaler.scale(10) > 13.5;
    final heroHeight = (media.size.height * (largeText ? 0.30 : 0.46)).clamp(
      220.0,
      620.0,
    );
    final bottom = math.max(media.viewPadding.bottom, 16.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: context.colors.background,
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _hero(heroHeight, media.padding.top),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: motionContentMaxWidth,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpace.gutter,
                            28,
                            AppSpace.gutter,
                            28,
                          ),
                          child: _details(context),
                        ),
                      ),
                    ),
                  ],
                ),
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

  Widget _hero(double height, double topInset) => SizedBox(
    height: height,
    child: ClipRRect(
      borderRadius: const BorderRadius.vertical(
        bottom: Radius.circular(AppRadius.hero),
      ),
      child: ColoredBox(
        color: const Color(0xFF0D2A6B),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              image: true,
              label: 'Demonstration of ${_exercise.shortTitle}',
              child: Padding(
                // A figure needs air around it. A clip fills the space.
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
            Positioned(
              left: 16,
              top: topInset + 8,
              child: GlassIconButton(
                icon: AppIcons.back,
                tooltip: 'Go back',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
            if (_exercise.demoVideoAsset != null)
              Positioned(
                left: AppSpace.gutter,
                right: AppSpace.gutter,
                bottom: 14,
                child: Text(
                  motionClipCredit,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                    shadows: const [Shadow(blurRadius: 8)],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _details(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final last = _history.lastResultFor(_exercise.exerciseId);
    final reference = _reference;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(_exercise.shortTitle, style: text.headlineLarge),
        ),
        const SizedBox(height: 10),
        Text(_exercise.instructions, style: text.bodyLarge),
        if (last != null) ...[
          const SizedBox(height: 14),
          Text(
            'Your last score was ${last.score.round()} out of 100.',
            style: text.titleMedium?.copyWith(color: colors.primary),
          ),
        ],
        const SizedBox(height: 30),
        Semantics(
          header: true,
          child: Text('Your coach watches', style: text.titleLarge),
        ),
        const SizedBox(height: 14),
        for (final point in _watched) _WatchedPoint(text: point),
        const SizedBox(height: 26),
        Semantics(
          header: true,
          child: Text('Before you start', style: text.titleLarge),
        ),
        const SizedBox(height: 10),
        Text(
          _exercise.posture == MotionExercisePosture.standing
              ? '${_exercise.setupHint} Keep a hand near something stable, '
                    'and ask someone to stay close if you feel unsteady.'
              : _exercise.setupHint,
          style: text.bodyLarge,
        ),
        if (reference != null) ...[
          const SizedBox(height: 22),
          Text(
            reference.isMeasured
                ? 'You are compared with measurements of the instructor in '
                      'the video.'
                : 'You are compared with a guide built from a movement '
                      'model. It is less exact than a measured instructor.',
            style: text.bodyMedium,
          ),
        ],
      ],
    );
  }

  /// What the engine measures in this exercise, in the order it matters.
  List<String> get _watched => [
    'How far you move, compared with the guide',
    switch (_exercise.engineSpec.laterality) {
      ExerciseLaterality.bilateralSync => 'Whether both sides move the same',
      ExerciseLaterality.alternating => 'Whether you switch sides each time',
      ExerciseLaterality.none => 'Whether you return all the way each time',
    },
    'Your pace, and how smooth each movement is',
  ];

  Widget _actions() {
    final available = motionCoachAvailable;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (available)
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
        else
          Text(
            'The camera coach is turned off right now.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: available && !_busy
              ? () => _leaveFor(
                  () => pickVideoForReport(
                    context,
                    _exercise,
                    library: _library,
                    history: _history,
                  ),
                )
              : null,
          child: const Text('Check a video instead'),
        ),
      ],
    );
  }
}

class _WatchedPoint extends StatelessWidget {
  const _WatchedPoint({required this.text});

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
