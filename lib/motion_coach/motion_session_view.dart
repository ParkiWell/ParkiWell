import 'dart:async';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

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

  /// Completed repetitions stay in memory. The camera is off, or it stays on
  /// for a while to keep a held recording.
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
    required this.tip,
    required this.problem,
    required this.showsInstructions,
    required this.onGuide,
    required this.onClose,
    required this.onStart,
    required this.onPause,
    required this.onContinue,
    required this.onSkip,
    required this.onSkipRest,
    required this.onFinish,
    required this.onEnd,
    required this.isAway,
    required this.pausedTooLong,
    required this.isSpeechOn,
    required this.onSpeech,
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

  /// Something to know that belongs to the latest repetition.
  final MotionMessage? tip;
  final MotionProblem? problem;
  final bool showsInstructions;
  final VoidCallback onGuide;
  final VoidCallback onClose;
  final VoidCallback onStart;
  final VoidCallback onPause;
  final VoidCallback onContinue;
  final VoidCallback onSkip;
  final VoidCallback onSkipRest;

  /// Asks whether to end an exercise that is under way.
  final VoidCallback onFinish;

  /// Ends the session with what was counted so far.
  final VoidCallback onEnd;

  /// Whether the session paused by itself because nobody was in view.
  final bool isAway;

  /// Whether the camera turned off because the pause was long.
  final bool pausedTooLong;
  final bool isSpeechOn;
  final VoidCallback onSpeech;

  bool get _isResting =>
      controller.phase == MotionRoutinePhase.rest && !controller.isRestOver;

  @override
  Widget build(BuildContext context) => MotionSpokenAloud(
    isOn: isSpeechOn,
    child: Scaffold(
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
    ),
  );

  Widget _buildPicture(BuildContext context) {
    final MotionCaptureDriver? driver = stage == MotionSessionStage.opening
        ? null
        : this.driver;
    final bool finishing = stage == MotionSessionStage.finishing;
    final bool moving = stage == MotionSessionStage.moving && !_isResting;
    final bool resting = stage == MotionSessionStage.moving && _isResting;
    final bool showsCamera = driver != null && !resting && !finishing;
    final bool isReading = showsCamera && showsInstructions;
    final bool isLost = moving && guidance != null;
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
              !isReading &&
              (moving ? isLost : !controller.isFramingReady))
            Padding(
              padding: EdgeInsets.only(top: MotionGaugeRing.topInset(context)),
              child: MotionBodyOutline(posture: exercise.posture),
            ),
          if (isReading)
            MotionInstructions(exercise: exercise, library: library),
          MotionGaugeRing(
            gauge: moving ? controller.gauge : clock,
            showGuide: moving,
            showGoal: moving,
            isLost: isLost || isAway,
          ),
          if (countdown case final int count)
            MotionCountdownNumber(value: count),
          _buildControls(),
          MotionSessionTopBar(
            onClose: finishing ? null : onClose,
            notes: _buildNotes(),
            end: stage == MotionSessionStage.placing
                ? MotionVoiceButton(isOn: isSpeechOn, onPressed: onSpeech)
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildControls() => switch (stage) {
    MotionSessionStage.placing => MotionPictureControls(
      start: controller.isStarted
          ? MotionPauseButton(onPressed: onPause)
          : null,
      end: MotionCapsuleButton(
        label: controller.isStarted && !controller.isRestOver
            ? 'Resume now'
            : 'Start now',
        onPressed: controller.isFramingReady && !isLaunching ? onStart : null,
      ),
    ),
    MotionSessionStage.moving => MotionPictureControls(
      start: MotionPauseButton(onPressed: onPause),
      end: _isResting
          ? MotionCapsuleButton(
              label: 'Skip rest',
              isPrimary: false,
              onPressed: onSkipRest,
            )
          : MotionCapsuleButton(
              label: isExercise ? 'Finish' : 'Skip',
              isPrimary: false,
              onPressed: isExercise ? onFinish : onSkip,
            ),
    ),
    _ => const SizedBox.shrink(),
  };

  List<Widget> _buildNotes() => <Widget>[
    if (isExercise && stage == MotionSessionStage.moving)
      MotionRecordingNote(isRecording: isRecording),
    if (!isExercise &&
        controller.stepCount > 1 &&
        stage == MotionSessionStage.moving)
      MotionRoutineProgress(
        current:
            controller.stepIndex +
            (controller.phase == MotionRoutinePhase.rest ? 2 : 1),
        total: controller.stepCount,
      ),
  ];

  Widget _buildPanel() {
    final Widget guide = MotionGuideTile(
      exercise: exercise,
      library: library,
      isOpen: showsInstructions,
      onTap: onGuide,
    );
    return switch (stage) {
      MotionSessionStage.opening => MotionSessionPanel(
        headline: const MotionPlainHeadline(
          text: 'Starting the camera',
          maximumSize: 48,
        ),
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
        guide: guide,
        // An exercise that has started has its own question for this.
        onSkip: isExercise || controller.phase == MotionRoutinePhase.active
            ? null
            : onSkip,
      ),
      _ when _isResting => MotionRestPanel(
        controller: controller,
        exercise: exercise,
      ),
      _ => MotionMovingPanel(
        controller: controller,
        lost: guidance,
        tip: tip,
        guide: guide,
      ),
    };
  }

  Widget _buildNotice() {
    final MotionProblem? problem = stage == MotionSessionStage.error
        ? this.problem
        : null;
    final MotionCorrection? correction = problem == null
        ? controller.lastCorrection
        : null;
    return MotionNoticePage(
      onClose: onClose,
      picture: problem != null
          ? const Icon(AppIcons.camera, size: 96, color: motionFollow)
          : _buildPausePicture(correction),
      title:
          problem?.title ??
          (controller.isStarted ? 'Session paused' : 'The camera is off'),
      body: <String>[
        if (problem == null) _pausedText else ...<String>[problem.body, ?_kept],
        if (correction != null) 'Latest suggestion: ${correction.cue.text}',
      ].join('\n\n'),
      actions: <Widget>[
        ..._remedies(problem),
        if (controller.canFinishEarly)
          MotionCapsuleButton(
            label: isExercise
                ? 'End session and view results'
                : 'End session and save results',
            isPrimary: false,
            onPressed: onEnd,
          ),
      ],
      note: controller.isStarted
          ? MotionVoiceButton(isOn: isSpeechOn, onPressed: onSpeech)
          : null,
    );
  }

  /// The movement that the latest suggestion is about next to the guide, or
  /// the guide alone.
  Widget _buildPausePicture(MotionCorrection? correction) {
    final List<Offset>? guide = library.guidePoses?[exercise.exerciseId];
    final List<Offset>? you = correction?.pose;
    if (correction != null &&
        you != null &&
        guide != null &&
        poseShowsCue(correction.cue.kind)) {
      return MotionCorrectionCard(you: you, guide: guide, exercise: exercise);
    }
    return MotionReferenceView(
      exercise: exercise,
      library: library,
      preferFigure: true,
      playing: false,
    );
  }

  /// The ways on from a pause or from [problem], the best one first.
  List<Widget> _remedies(MotionProblem? problem) {
    Widget settings({required bool isPrimary}) => MotionCapsuleButton(
      label: 'Open device settings',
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

  /// The repetitions that a pause or a problem does not lose, or null. They
  /// are in memory only.
  String? get _kept => switch (controller.repSerial) {
    0 => null,
    1 => 'Your repetition is kept while the app stays open.',
    final int count =>
      'Your $count repetitions are kept while the app stays open.',
  };

  /// What the pause keeps and what the camera does meanwhile.
  String get _pausedText {
    if (!controller.isStarted) {
      return <String>[
        if (pausedTooLong) 'The camera turned off after 2 minutes.',
        "Open the camera when you're ready to get into position.",
      ].join(' ');
    }
    return <String>[
      ?_kept,
      if (driver != null && isRecording) ...<String>[
        'The camera stays on, and nothing is recorded.',
        'After 2 minutes, it turns off and the video is deleted.',
      ] else ...<String>[
        pausedTooLong
            ? 'The camera turned off after 2 minutes.'
            : 'The camera is off.',
        if (isExercise)
          'There is no video of this session, so your report will use the '
              'movement measurements only.',
      ],
    ].join(' ');
  }
}
