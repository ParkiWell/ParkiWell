import 'dart:async';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show LiveExerciseCue;

import '../theme/app_icons.dart';
import 'motion_capture_driver.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_routine_controller.dart';
import 'motion_session_camera.dart';
import 'motion_session_cue.dart';
import 'motion_session_framing.dart';
import 'motion_session_gauge.dart';
import 'motion_session_notices.dart';
import 'motion_session_outline.dart';
import 'motion_pose_compare.dart';
import 'motion_session_panel.dart';
import 'motion_session_panels.dart';
import 'motion_session_stage.dart';

/// Which part of a session is on screen.
enum MotionSessionStage {
  opening,

  /// The person gets into view. A countdown starts the session once they
  /// have settled.
  placing,
  moving,
  finishing,

  /// Completed repetitions are kept. The camera is off, or it stays on to
  /// keep a held recording.
  paused,
  error,
}

/// Draws a session: a picture with the ring around it, and the panel under
/// it. It holds no state, and it is rebuilt only when the words or the count
/// change. The joints and the ring repaint themselves.
class MotionSessionView extends StatelessWidget {
  const MotionSessionView({
    super.key,
    required this.stage,
    required this.controller,
    required this.exercise,
    required this.library,
    required this.isExercise,
    required this.driver,
    required this.isRecording,
    required this.clock,
    required this.countdown,
    required this.isLaunching,
    required this.guidance,
    required this.problem,
    required this.guideIsLarge,
    required this.onGuide,
    required this.onClose,
    required this.onStart,
    required this.onPause,
    required this.onContinue,
    required this.onSkip,
    required this.onSkipRest,
    required this.onFinish,
  });

  final MotionSessionStage stage;
  final MotionRoutineController controller;

  /// The exercise under way, or the next one during a rest.
  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary library;

  /// True for a single recorded exercise, false for a routine.
  final bool isExercise;

  /// The camera, or null while it has no picture.
  final MotionCaptureDriver? driver;
  final bool isRecording;

  /// Moves the ring by time while the person is not moving it.
  final ValueListenable<MotionGauge> clock;
  final int? countdown;
  final bool isLaunching;
  final MotionMessage? guidance;
  final MotionProblem? problem;
  final bool guideIsLarge;
  final VoidCallback onGuide;
  final VoidCallback onClose;
  final VoidCallback onStart;
  final VoidCallback onPause;
  final VoidCallback onContinue;
  final VoidCallback onSkip;
  final VoidCallback onSkipRest;
  final VoidCallback onFinish;

  bool get _isResting => controller.phase == MotionRoutinePhase.rest;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: motionNight,
    body: switch (stage) {
      MotionSessionStage.paused || MotionSessionStage.error => _buildNotice(),
      _ => Column(
        children: <Widget>[
          Expanded(child: _buildPicture(context)),
          _buildPanel(),
        ],
      ),
    },
  );

  Widget _buildPicture(BuildContext context) {
    final MotionCaptureDriver? driver = stage == MotionSessionStage.opening
        ? null
        : this.driver;
    final bool finishing = stage == MotionSessionStage.finishing;
    final bool moving = stage == MotionSessionStage.moving && !_isResting;
    final bool resting =
        stage == MotionSessionStage.moving &&
        _isResting &&
        !controller.waitingForNextFraming;
    final bool showsCamera = driver != null && !resting && !finishing;
    return MotionPictureFrame(
      aspectRatio: driver?.aspectRatio ?? 4 / 3,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (finishing)
            MotionTotal(count: controller.repSerial)
          else if (showsCamera)
            MotionCameraView(
              driver: driver,
              controller: controller,
              exercise: exercise,
            )
          else
            MotionGuideStage(
              exercise: exercise,
              library: library,
              isNext: resting,
            ),
          // The tracked joints take over from the outline once every needed
          // part of the body is in view.
          if (showsCamera &&
              !moving &&
              !guideIsLarge &&
              !controller.isFramingReady)
            Padding(
              padding: EdgeInsets.only(top: MotionGaugeRing.topInset(context)),
              child: MotionBodyOutline(posture: exercise.posture),
            ),
          MotionGaugeRing(
            gauge: moving ? controller.gauge : clock,
            // The correction card covers the label that explains the bead.
            showGuide: moving && !_showsCorrection,
            showGoal: moving,
          ),
          if (moving && !guideIsLarge) _buildCorrection(context),
          if (countdown case final int count)
            MotionCountdownNumber(value: count),
          MotionSessionTopBar(
            onClose: finishing ? null : onClose,
            note: _buildNote(),
            guide: showsCamera
                ? MotionGuideTile(
                    exercise: exercise,
                    library: library,
                    isLarge: guideIsLarge,
                    onTap: onGuide,
                  )
                : null,
            guideIsLarge: guideIsLarge,
          ),
        ],
      ),
    );
  }

  bool get _showsCorrection {
    final LiveExerciseCue? cue = guidance == null ? controller.cue : null;
    return cue != null && cue.isCorrective && poseShowsCue(cue.kind);
  }

  /// The last repetition next to the guide, while its correction is on
  /// screen. It hides while the person moves, so they can see themselves.
  Widget _buildCorrection(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MotionGaugeRing.inset + 16,
        MotionGaugeRing.topInset(context) + 40,
        MotionGaugeRing.inset + 16,
        MotionGaugeRing.inset + 16,
      ),
      child: ValueListenableBuilder<MotionGauge>(
        valueListenable: controller.gauge,
        builder: (BuildContext context, MotionGauge gauge, _) =>
            MotionCorrectionCard(
              you: _showsCorrection && gauge.progress < 0.25
                  ? controller.lastRepPose
                  : null,
              guide: library.guidePoses?[exercise.exerciseId],
              exercise: exercise,
            ),
      ),
    );
  }

  Widget? _buildNote() {
    if (isExercise) {
      return stage == MotionSessionStage.moving
          ? MotionRecordingNote(isRecording: isRecording)
          : null;
    }
    if (controller.stepCount < 2 || stage == MotionSessionStage.finishing) {
      return null;
    }
    return MotionRoutineProgress(
      current: controller.stepIndex + (_isResting ? 2 : 1),
      total: controller.stepCount,
    );
  }

  Widget _buildPanel() => switch (stage) {
    MotionSessionStage.opening => MotionSessionPanel(
      headline: const MotionPlainHeadline(text: 'Starting the camera'),
      status: MotionExerciseName(exercise: exercise),
    ),
    MotionSessionStage.finishing => MotionFinishingPanel(
      completed:
          controller.phase == MotionRoutinePhase.complete &&
          !controller.endedEarly,
      count: controller.repSerial,
      next: isExercise ? 'Preparing your report' : 'Saving your results',
    ),
    MotionSessionStage.placing => MotionPlacingPanel(
      exercise: exercise,
      problem: guidance,
      help: framingHelp(controller),
      isCountingDown: countdown != null || isLaunching,
      isResuming: controller.isStarted,
      onStart: controller.isFramingReady && !isLaunching ? onStart : null,
    ),
    _ when _isResting => MotionRestPanel(
      controller: controller,
      exercise: exercise,
      problem: guidance,
      help: framingHelp(controller),
      onPause: onPause,
      onSkipRest: onSkipRest,
    ),
    _ => MotionMovingPanel(
      controller: controller,
      lost: guidance,
      onPause: onPause,
      onFinish: isExercise ? onFinish : null,
      onSkip: onSkip,
    ),
  };

  Widget _buildNotice() {
    final MotionProblem? problem = stage == MotionSessionStage.error
        ? this.problem
        : null;
    return MotionNoticePage(
      onClose: onClose,
      picture: problem != null
          ? const Icon(AppIcons.camera, size: 96, color: motionFollow)
          : MotionReferenceView(
              exercise: exercise,
              library: library,
              preferFigure: true,
              playing: false,
            ),
      title:
          problem?.title ??
          (controller.isStarted ? 'Session paused' : 'The camera is off'),
      body: problem == null
          ? _pausedText
          : <String>[problem.body, ?_kept].join('\n\n'),
      actions: <Widget>[
        ..._remedies(problem),
        if (controller.canFinishEarly)
          MotionCapsuleButton(
            label: isExercise
                ? 'End session and view results'
                : 'End session and save results',
            isPrimary: false,
            onPressed: onFinish,
          ),
      ],
    );
  }

  /// The ways on from a pause or from [problem], the best one first.
  List<Widget> _remedies(MotionProblem? problem) {
    Widget settings({required bool isPrimary}) => MotionCapsuleButton(
      label: 'Open settings',
      isPrimary: isPrimary,
      onPressed: () => unawaited(AppSettings.openAppSettings()),
    );
    Widget reopen(String label, {bool isPrimary = true}) => MotionCapsuleButton(
      label: label,
      isPrimary: isPrimary,
      onPressed: onContinue,
    );
    return switch (problem?.remedy) {
      null => <Widget>[
        reopen(controller.isStarted ? 'Resume session' : 'Open the camera'),
      ],
      MotionRemedy.tryAgain => <Widget>[reopen('Try again')],
      MotionRemedy.tryAgainOrSettings => <Widget>[
        reopen('Try again'),
        settings(isPrimary: false),
      ],
      MotionRemedy.settings => <Widget>[
        settings(isPrimary: true),
        reopen('Try again', isPrimary: false),
      ],
      MotionRemedy.none => <Widget>[
        MotionCapsuleButton(label: 'Go back', onPressed: onClose),
      ],
    };
  }

  /// The repetitions that a pause or a problem does not lose, or null.
  String? get _kept => switch (controller.repSerial) {
    0 => null,
    1 => '1 completed repetition is saved for this session.',
    final int count =>
      '$count completed repetitions are saved for this session.',
  };

  /// What the pause keeps and what the camera does meanwhile.
  String get _pausedText {
    if (!controller.isStarted) {
      return "Open the camera when you're ready to get into position.";
    }
    final String kept = _kept == null ? '' : '$_kept ';
    if (!isExercise) return '${kept}The camera is off until you resume.';
    if (driver != null && isRecording) {
      return '${kept}Recording is paused until you resume.';
    }
    return '${kept}The camera is off, and there is no video of this session. '
        'Your report will use the movement measurements only.';
  }
}
