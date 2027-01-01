import 'dart:async';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../utils/words.dart';
import 'figure/figure_timing.dart';
import 'figure/motion_figure.dart';
import 'motion_capture_driver.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_exercise_instructions.dart' show motionStopAdvice;
import 'motion_routine_controller.dart';
import 'motion_session_camera.dart';
import 'motion_session_framing.dart';
import 'motion_session_gauge.dart';
import 'motion_session_message.dart';
import 'motion_session_notices.dart';
import 'motion_session_outline.dart';
import 'motion_session_pages.dart';
import 'motion_session_panel.dart';
import 'motion_session_stage.dart';
import 'motion_session_words.dart';

/// Which part of a session is on screen.
enum MotionSessionStage {
  opening,

  /// The person gets into view.
  placing,

  /// The person is in position. A raised hand or a tap starts the countdown.
  ready,
  countdown,
  moving,

  /// Between two exercises of a routine, for as long as the person wants.
  resting,
  finishing,

  /// The camera is off, or it stays on for a while to keep a held recording.
  paused,
  error,
}

/// What a session tells its view, apart from the state of its controller.
@immutable
class MotionSessionFacts {
  const MotionSessionFacts({
    required this.stage,
    required this.isExercise,
    required this.driver,
    required this.isRecording,
    required this.guidance,
    required this.secondsLeft,
    required this.startsByItself,
    required this.startsWhenPlaced,
    required this.offersAutoStart,
    required this.isStuck,
    required this.offersHelp,
    required this.isSlowToOpen,
    required this.isAway,
    required this.isSaved,
    required this.lostVideo,
    required this.pausedTooLong,
    required this.isCompleted,
    required this.problem,
    required this.isSpeechOn,
  });

  final MotionSessionStage stage;

  /// True for a single recorded exercise, false for a routine.
  final bool isExercise;

  /// The camera, or null while it has no picture.
  final MotionCaptureDriver? driver;
  final bool isRecording;

  /// Set while the camera cannot see enough of the person.
  final MotionMessage? guidance;

  /// Seconds before the exercise starts, or null while nothing counts down.
  final int? secondsLeft;

  /// Whether [secondsLeft] runs before the countdown, by the setting.
  final bool startsByItself;

  /// Whether the person tapped "Start" before they were in position.
  final bool startsWhenPlaced;
  final bool offersAutoStart;

  /// Whether the person has not got into view for a long time, so the exercise
  /// can start without that.
  final bool isStuck;
  final bool offersHelp;
  final bool isSlowToOpen;

  /// Whether the session paused by itself because nobody was in view.
  final bool isAway;

  /// Whether every repetition so far is stored.
  final bool isSaved;

  /// Whether a recording was deleted because the camera turned off.
  final bool lostVideo;
  final bool pausedTooLong;

  /// Whether the session ended with the last repetition of its goal, and not
  /// with a time limit or because the person ended it.
  final bool isCompleted;
  final MotionProblem? problem;
  final bool isSpeechOn;
}

/// What a person can do in a session.
@immutable
class MotionSessionActions {
  const MotionSessionActions({
    required this.close,
    required this.start,
    required this.wait,
    required this.startAutomatically,
    required this.help,
    required this.pause,
    required this.resume,
    required this.ready,
    required this.skip,
    required this.finish,
    required this.end,
    required this.toggleSpeech,
  });

  final VoidCallback close;

  /// Starts the countdown now or once the person is in position. It starts now
  /// as well when they are stuck.
  final VoidCallback start;

  /// Takes back a start that has not happened yet.
  final VoidCallback wait;
  final VoidCallback startAutomatically;
  final VoidCallback help;
  final VoidCallback pause;
  final VoidCallback resume;

  /// Ends a rest.
  final VoidCallback ready;
  final VoidCallback skip;

  /// Asks whether to end an exercise that is under way.
  final VoidCallback finish;

  /// Ends the session with what was counted so far.
  final VoidCallback end;
  final VoidCallback toggleSpeech;
}

/// Draws a session. It holds no state, and it is rebuilt only when the words or
/// the count change. The joints and the ring repaint themselves.
class MotionSessionView extends StatelessWidget {
  const MotionSessionView({
    super.key,
    required this.controller,
    required this.exercise,
    required this.facts,
    required this.actions,
  });

  final MotionRoutineController controller;

  /// The exercise under way, or the next one before it has started.
  final MotionExerciseDefinition exercise;
  final MotionSessionFacts facts;
  final MotionSessionActions actions;

  MotionSessionStage get _stage => facts.stage;

  /// Whether this exercise was under way before.
  bool get _continues => controller.phase == MotionRoutinePhase.active;
  bool get _isRoutine => !facts.isExercise && controller.stepCount > 1;

  /// Whether the camera misses something that the count needs.
  bool get _isLost =>
      facts.guidance != null ||
      (controller.startsAnyway && !controller.isFramingReady);

  @override
  Widget build(BuildContext context) => MotionSpokenAloud(
    isOn: facts.isSpeechOn,
    child: Scaffold(
      backgroundColor: motionNight,
      body: switch (_stage) {
        MotionSessionStage.error => _buildProblem(facts.problem!),
        MotionSessionStage.paused =>
          controller.isStarted ? _buildPause() : _buildCameraOff(),
        MotionSessionStage.resting => MotionRestPage(
          controller: controller,
          isCameraOn: facts.driver != null,
          isSpeechOn: facts.isSpeechOn,
          onSpeech: actions.toggleSpeech,
          onClose: actions.close,
          onReady: actions.ready,
          onSkip: actions.skip,
        ),
        _ => MotionLiveLayout(
          picture: _buildPicture(context),
          headline: MotionHeadline(
            _message,
            announces: _stage != MotionSessionStage.countdown,
          ),
          status: _buildStatus(),
          figure: _buildFigure(),
        ),
      },
    ),
  );

  // The picture.

  Widget _buildPicture(BuildContext context) {
    final MotionCaptureDriver? driver = facts.driver;
    final bool finishing = _stage == MotionSessionStage.finishing;
    final bool moving = _stage == MotionSessionStage.moving;
    final bool showsCamera =
        driver != null && !finishing && _stage != MotionSessionStage.opening;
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
              showsJoints: _stage == MotionSessionStage.placing,
            )
          else
            Padding(
              padding: EdgeInsets.fromLTRB(
                36,
                MotionRing.topInset(context) + 60,
                36,
                MotionRing.inset + 22,
              ),
              child: ExcludeSemantics(
                child: MotionFigure.still(exercise: exercise),
              ),
            ),
          if (showsCamera &&
              facts.guidance != null &&
              (moving || _stage == MotionSessionStage.placing))
            Padding(
              padding: EdgeInsets.only(top: MotionRing.topInset(context)),
              child: MotionBodyOutline(exercise: exercise),
            ),
          MotionRing(
            fill: moving ? controller.fill : null,
            isLost: _isLost && showsCamera,
          ),
          if (_stage == MotionSessionStage.countdown)
            if (facts.secondsLeft case final int seconds)
              MotionCountdownNumber(value: seconds),
          _buildControls(),
          MotionSessionTopBar(
            onClose: finishing ? null : actions.close,
            notes: <Widget>[
              if (facts.isExercise && moving)
                MotionRecordingNote(isRecording: facts.isRecording),
              if (_isRoutine && !finishing)
                MotionRoutineProgress(
                  current: controller.upcomingExercise == null
                      ? controller.stepIndex + 1
                      : controller.stepIndex + 2,
                  total: controller.stepCount,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildControls() {
    // The pause page has the voice as well, so it leaves this corner once there
    // is something to pause.
    final Widget? start = facts.isStuck && !controller.isStarted
        // The words of the other button need the room.
        ? null
        : controller.isStarted
        ? MotionPauseButton(onPressed: actions.pause)
        : MotionVoiceButton(
            isOn: facts.isSpeechOn,
            onPressed: actions.toggleSpeech,
          );
    return switch (_stage) {
      MotionSessionStage.placing ||
      MotionSessionStage.ready ||
      MotionSessionStage.countdown => MotionPictureControls(
        start: start,
        end:
            facts.secondsLeft != null ||
                facts.startsWhenPlaced && !facts.isStuck
            ? MotionCapsuleButton(
                label: 'Wait',
                isPrimary: false,
                onPressed: actions.wait,
              )
            : MotionCapsuleButton(
                label: facts.isStuck ? '$_startLabel anyway' : _startLabel,
                // It cannot start the exercise yet, or not fully.
                isPrimary: _stage == MotionSessionStage.ready,
                onPressed: actions.start,
              ),
      ),
      MotionSessionStage.moving => MotionPictureControls(
        start: start,
        end: MotionCapsuleButton(
          label: facts.isExercise ? 'Finish' : 'Skip',
          isPrimary: false,
          onPressed: facts.isExercise ? actions.finish : actions.skip,
        ),
      ),
      _ => const SizedBox.shrink(),
    };
  }

  String get _startLabel => _continues ? 'Continue' : 'Start';

  /// The repetitions from before a break in this exercise, such as "2 of 5
  /// repetitions". Until an exercise has started, the controller holds the count
  /// of the one before it.
  String? get _progress => _continues && controller.completedRepetitions > 0
      ? countOf(controller.completedRepetitions, controller.targetRepetitions)
      : null;

  // The words.

  MotionMessage get _message {
    if (facts.guidance case final MotionMessage guidance) return guidance;
    switch (_stage) {
      case MotionSessionStage.opening:
        return const MotionMessage('Starting the camera');
      case MotionSessionStage.placing:
        return const MotionMessage('Stay where you are');
      case MotionSessionStage.ready:
        return MotionMessage(
          facts.startsByItself && facts.secondsLeft != null
              ? 'Starting in ${facts.secondsLeft} seconds'
              : controller.seesHands
              ? 'Raise one hand to ${_continues ? 'continue' : 'start'}'
              : "Tap $_startLabel when you're ready",
        );
      case MotionSessionStage.countdown:
        return const MotionMessage('Get ready');
      case MotionSessionStage.finishing:
        return MotionMessage(
          !facts.isCompleted
              ? 'Session ended'
              : facts.isExercise
              ? 'Exercise completed'
              : 'Routine completed',
        );
      case MotionSessionStage.moving:
        return liveMessage(controller);
      case MotionSessionStage.resting ||
          MotionSessionStage.paused ||
          MotionSessionStage.error:
        return const MotionMessage('');
    }
  }

  Widget _buildStatus() => switch (_stage) {
    MotionSessionStage.opening => MotionStatus(
      title: exercise.shortTitle,
      body: facts.isSlowToOpen
          ? "This can take a few seconds. Nothing starts until you're ready. "
                '$motionStopAdvice'
          : motionStopAdvice,
    ),
    MotionSessionStage.placing => _buildPlacing(),
    MotionSessionStage.ready => _buildReady(),
    MotionSessionStage.countdown => MotionStatus(
      title: exercise.shortTitle,
      body: controller.startsAnyway
          ? 'Motion Coach counts only what the camera can see.'
          : exercise.start,
    ),
    MotionSessionStage.finishing => MotionStatus(
      title: facts.isExercise ? 'Preparing your report' : 'Saving your results',
    ),
    _ => MotionCount(controller: controller, isCounting: !_isLost),
  };

  Widget _buildPlacing() {
    final Widget? skip =
        facts.isExercise || controller.phase == MotionRoutinePhase.active
        ? null
        : MotionCapsuleButton(
            label: 'Skip exercise',
            isPrimary: false,
            onPressed: actions.skip,
          );
    if (facts.offersHelp) {
      return MotionStatus(
        title: exercise.shortTitle,
        actions: <Widget>[
          MotionCapsuleButton(
            label: 'Positioning help',
            onPressed: actions.help,
          ),
          ?skip,
        ],
      );
    }
    return MotionStatus(
      title: facts.isAway ? 'Paused' : _progress ?? exercise.shortTitle,
      body: facts.startsWhenPlaced
          ? SessionLines.startsWhenPlaced
          : framingHelp(controller) ??
                (facts.isAway
                    ? '${countOf(controller.completedRepetitions, controller.targetRepetitions)}. '
                          'Take all the time you need.'
                    : exercise.setupHint),
      actions: <Widget>[?skip],
    );
  }

  Widget _buildReady() {
    if (facts.offersAutoStart) {
      return MotionStatus(
        title: 'Start without raising a hand?',
        body: "Motion Coach can start 10 seconds after you're in position.",
        actions: <Widget>[
          MotionCapsuleButton(
            label: 'Start automatically',
            isPrimary: false,
            onPressed: actions.startAutomatically,
          ),
        ],
      );
    }
    // The advice comes before the first movement of a session, whichever way
    // led here. The button beside it says by itself what it does.
    final bool isFirst = !_continues && controller.repSerial == 0;
    return MotionStatus(
      title: SessionLines.inPosition,
      isDone: true,
      needsBody: isFirst,
      body: isFirst
          ? motionStopAdvice
          : facts.secondsLeft != null
          ? 'Tap "Wait" if you need more time.'
          : _progress == null && !controller.seesHands
          ? null
          : <String>[
              if (_progress case final String done) '$done.',
              if (controller.seesHands) 'You can also tap $_startLabel.',
            ].join(' '),
    );
  }

  Widget? _buildFigure() => switch (_stage) {
    MotionSessionStage.ready
        when facts.secondsLeft == null && controller.seesHands =>
      MotionFigure.handSign(exercise: exercise),
    // Nobody has to move yet, so the figure waits in the starting position.
    MotionSessionStage.placing || MotionSessionStage.ready =>
      MotionFigure.still(exercise: exercise, at: FigureMoment.start),
    MotionSessionStage.countdown => MotionPhaseFigure(
      exercise: exercise,
      phase: FigurePhase.comingBack,
    ),
    MotionSessionStage.moving => MotionPhaseFigure(
      exercise: exercise,
      phase: facts.guidance == null ? controller.live.half : null,
      otherSide: controller.live.isOtherSide,
    ),
    _ => null,
  };

  // The pages without a picture.

  Widget _buildPause() => MotionPausedPage(
    controller: controller,
    isExercise: facts.isExercise,
    camera: facts.driver != null && facts.isRecording
        ? MotionPauseCamera.holdsRecording
        : facts.pausedTooLong
        ? MotionPauseCamera.turnedOff
        : MotionPauseCamera.off,
    lostVideo: facts.lostVideo,
    isSaved: facts.isSaved,
    isSpeechOn: facts.isSpeechOn,
    onSpeech: actions.toggleSpeech,
    onClose: actions.close,
    onResume: actions.resume,
    onEnd: actions.end,
    onLeave: actions.close,
  );

  Widget _buildCameraOff() => MotionNoticePage(
    onClose: actions.close,
    picture: const Icon(AppIcons.camera, size: 96, color: motionFollow),
    title: facts.pausedTooLong ? 'The camera turned off' : 'The camera is off',
    body: facts.pausedTooLong
        ? "No one was in view for 2 minutes. Turn on the camera when you're "
              'ready.'
        : "Turn on the camera when you're ready.",
    actions: <Widget>[
      MotionCapsuleButton(
        label: 'Turn on the camera',
        onPressed: actions.resume,
      ),
    ],
  );

  Widget _buildProblem(MotionProblem problem) => MotionNoticePage(
    onClose: actions.close,
    picture: const Icon(AppIcons.camera, size: 96, color: motionFollow),
    title: problem.title,
    body: <String>[
      problem.body,
      if (controller.repSerial case final int count when count > 0)
        facts.isSaved
            ? 'Your ${counted(count, 'repetition')} '
                  '${count == 1 ? 'is' : 'are'} saved on this device.'
            : "Keep ParkiWell open so you don't lose your "
                  '${counted(count, 'repetition')}.',
    ].join('\n\n'),
    actions: <Widget>[
      ..._remedies(problem),
      if (controller.canFinishEarly)
        MotionCapsuleButton(
          label: facts.isExercise
              ? 'End session and view results'
              : 'End session and save results',
          isPrimary: false,
          onPressed: actions.end,
        ),
    ],
  );

  /// The ways on from [problem], the best one first.
  List<Widget> _remedies(MotionProblem problem) {
    Widget settings({required bool isPrimary}) => MotionCapsuleButton(
      label: 'Open device settings',
      isPrimary: isPrimary,
      onPressed: () => unawaited(AppSettings.openAppSettings()),
    );
    Widget again({bool isPrimary = true}) => MotionCapsuleButton(
      label: 'Try again',
      isPrimary: isPrimary,
      onPressed: actions.resume,
    );
    return switch (problem.remedy) {
      MotionRemedy.tryAgain => <Widget>[again()],
      MotionRemedy.tryAgainOrSettings => <Widget>[
        again(),
        settings(isPrimary: false),
      ],
      MotionRemedy.settings => <Widget>[
        settings(isPrimary: true),
        again(isPrimary: false),
      ],
      MotionRemedy.none => <Widget>[
        MotionCapsuleButton(label: 'Go back', onPressed: actions.close),
      ],
    };
  }
}

/// The headline of an exercise that is under way.
MotionMessage liveMessage(MotionRoutineController controller) {
  final live = controller.live;
  if (live.isSuggestion) {
    return MotionMessage(
      live.text,
      tone: live.isPraise
          ? MotionMessageTone.praise
          : MotionMessageTone.suggestion,
    );
  }
  if (controller.isNearTimeLimit) {
    return MotionMessage(
      controller.isAtLongestEnd
          ? SessionLines.endsSoon
          : SessionLines.endsUnlessMoving,
      tone: MotionMessageTone.notice,
    );
  }
  return MotionMessage(live.text);
}

/// "2 of 5 repetitions", with the number as large as the panel allows.
class MotionCount extends StatelessWidget {
  const MotionCount({
    super.key,
    required this.controller,
    required this.isCounting,
  });

  final MotionRoutineController controller;
  final bool isCounting;

  @override
  Widget build(BuildContext context) => MotionBigNumber(
    value: controller.completedRepetitions,
    target: controller.targetRepetitions,
    note: isCounting ? null : 'Counting is paused.',
  );
}
