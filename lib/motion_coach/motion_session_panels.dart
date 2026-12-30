import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_routine_controller.dart';
import 'motion_session_cue.dart';
import 'motion_session_panel.dart';

/// The name of the exercise, where the count will be.
class MotionExerciseName extends StatelessWidget {
  const MotionExerciseName({super.key, required this.exercise, this.help});

  final MotionExerciseDefinition exercise;

  /// Takes the place of the name while the person needs more help.
  final String? help;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    if (help case final String help) {
      // The help is a sentence to act on, so it shrinks before it is cut.
      return MotionFittedText(
        help,
        maximumSize: MediaQuery.textScalerOf(context).scale(18),
        style: theme.titleSmall!.copyWith(color: Colors.white),
      );
    }
    return Text(
      exercise.shortTitle,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: theme.titleLarge!.copyWith(color: Colors.white),
    );
  }
}

/// Getting into place, and the countdown that follows.
class MotionPlacingPanel extends StatelessWidget {
  const MotionPlacingPanel({
    super.key,
    required this.exercise,
    required this.problem,
    required this.help,
    required this.isCountingDown,
    required this.isResuming,
    required this.onStart,
  });

  final MotionExerciseDefinition exercise;
  final MotionMessage? problem;
  final String? help;
  final bool isCountingDown;
  final bool isResuming;

  /// Null while too little of the body is in view to start.
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    return MotionSessionPanel(
      headline: isCountingDown
          ? const MotionPlainHeadline(text: 'Get ready to move')
          : _guidance(problem),
      status: MotionExerciseName(exercise: exercise, help: help),
      controls: <Widget>[
        MotionCapsuleButton(
          label: isResuming ? 'Resume now' : 'Start now',
          onPressed: onStart,
        ),
      ],
    );
  }
}

/// What to do to be seen, or word that this is the right place.
Widget _guidance(MotionMessage? problem) =>
    MotionPlainHeadline(text: problem?.text ?? "You're in view.");

/// Moving: one message at a time over the count.
class MotionMovingPanel extends StatelessWidget {
  const MotionMovingPanel({
    super.key,
    required this.controller,
    required this.lost,
    required this.onPause,
    required this.onFinish,
    required this.onSkip,
  });

  final MotionRoutineController controller;

  /// Set while too little of the body is in view to count.
  final MotionMessage? lost;
  final VoidCallback onPause;

  /// Ends a single exercise. Null in a routine.
  final VoidCallback? onFinish;

  /// Leaves the current exercise of a routine.
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final LiveExerciseCue? cue = controller.cue;
    final int count = controller.completedRepetitions;
    final int target = controller.targetRepetitions;
    final MotionMessage? message =
        lost ?? (cue == null ? null : MotionMessage.fromCue(cue));
    return MotionSessionPanel(
      headline: message != null
          ? MotionMessageBand(message: message)
          : MotionPlainHeadline(
              text: count == 0
                  ? 'Follow the guide'
                  : controller.currentExercise.shortTitle,
            ),
      status: MotionBigNumber(
        value: count,
        total: 'of $target',
        unit: 'reps',
        label: '$count of $target repetitions',
      ),
      controls: <Widget>[
        _pauseButton(onPause),
        if (onFinish case final VoidCallback finish)
          MotionCapsuleButton(
            label: 'Finish',
            isPrimary: false,
            onPressed: finish,
          )
        else
          MotionCapsuleButton(
            label: 'Skip',
            isPrimary: false,
            onPressed: onSkip,
          ),
      ],
    );
  }
}

/// A rest: the seconds left, then help with getting into place for the next
/// exercise when that is still needed.
class MotionRestPanel extends StatelessWidget {
  const MotionRestPanel({
    super.key,
    required this.controller,
    required this.exercise,
    required this.problem,
    required this.help,
    required this.onPause,
    required this.onSkipRest,
  });

  final MotionRoutineController controller;

  /// The exercise that comes next.
  final MotionExerciseDefinition exercise;
  final MotionMessage? problem;
  final String? help;
  final VoidCallback onPause;
  final VoidCallback onSkipRest;

  @override
  Widget build(BuildContext context) {
    if (controller.waitingForNextFraming) {
      return MotionSessionPanel(
        headline: _guidance(problem),
        status: MotionExerciseName(exercise: exercise, help: help),
        controls: <Widget>[_pauseButton(onPause)],
      );
    }
    final int seconds = controller.restRemainingSeconds.ceil();
    return MotionSessionPanel(
      headline: const MotionPlainHeadline(text: 'Rest a moment'),
      status: MotionBigNumber(
        value: seconds,
        unit: seconds == 1 ? 'second' : 'seconds',
        label: seconds == 1
            ? '1 second of rest left'
            : '$seconds seconds of rest left',
      ),
      controls: <Widget>[
        _pauseButton(onPause),
        MotionCapsuleButton(
          label: 'Skip rest',
          isPrimary: false,
          onPressed: onSkipRest,
        ),
      ],
    );
  }
}

/// The last moment, while the recording or the results are saved.
class MotionFinishingPanel extends StatelessWidget {
  const MotionFinishingPanel({
    super.key,
    required this.completed,
    required this.count,
    required this.next,
  });

  final bool completed;
  final int count;

  /// What is being prepared.
  final String next;

  @override
  Widget build(BuildContext context) => MotionSessionPanel(
    headline: MotionMessageBand(
      message: MotionMessage(
        tone: count > 0 ? MotionMessageTone.praise : MotionMessageTone.notice,
        icon: count > 0 ? AppIcons.check : null,
        text: completed ? 'Session complete' : 'Session ended',
      ),
    ),
    status: Text(
      next,
      style: Theme.of(
        context,
      ).textTheme.titleLarge!.copyWith(color: Colors.white),
    ),
  );
}

/// The largest control during a session, because it is the one a person may
/// need at once.
Widget _pauseButton(VoidCallback onPause) => MotionRoundButton(
  icon: AppIcons.pause,
  label: 'Pause session',
  color: motionAction,
  dimension: 76,
  onPressed: onPause,
);
