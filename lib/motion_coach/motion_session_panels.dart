import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_routine_controller.dart';
import 'motion_session_cue.dart';
import 'motion_session_panel.dart';
import 'motion_session_stage.dart' show MotionGuideTile;

/// The name of the exercise, where the count will be.
class MotionExerciseName extends StatelessWidget {
  const MotionExerciseName({super.key, required this.exercise, this.help});

  final MotionExerciseDefinition exercise;

  /// A sentence for someone who reads it near the phone.
  final String? help;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints box) {
      final TextTheme theme = Theme.of(context).textTheme;
      final String? help = this.help;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // The sentence to act on takes a small space alone.
          if (help == null || box.maxHeight > 110)
            Text(
              exercise.shortTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.titleLarge!.copyWith(color: Colors.white),
            ),
          if (help != null) ...<Widget>[
            const SizedBox(height: 6),
            Flexible(
              child: MotionFittedText(
                help,
                maximumSize: MediaQuery.textScalerOf(context).scale(18),
                style: theme.titleSmall!.copyWith(
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Getting into place, and the countdown that follows.
class MotionPlacingPanel extends StatelessWidget {
  const MotionPlacingPanel({
    super.key,
    required this.exercise,
    required this.problem,
    required this.help,
    required this.isCountingDown,
    required this.guide,
    required this.onSkip,
  });

  final MotionExerciseDefinition exercise;
  final MotionMessage? problem;
  final String? help;
  final bool isCountingDown;
  final Widget guide;

  /// Leaves out an exercise that needs more room than there is. Null for a
  /// single exercise.
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final MotionMessage? problem = isCountingDown ? null : this.problem;
    return MotionSessionPanel(
      headline: problem != null
          ? MotionMessageBand(message: problem)
          : MotionPlainHeadline(
              text: isCountingDown ? 'Get ready' : "You're in view",
              isSpoken: isCountingDown,
            ),
      status: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Flexible(
            child: MotionExerciseName(
              exercise: exercise,
              help: help ?? problem?.text,
            ),
          ),
          if (onSkip case final VoidCallback skip) ...<Widget>[
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: MotionCapsuleButton(
                label: 'Skip exercise',
                isPrimary: false,
                onPressed: skip,
              ),
            ),
          ],
        ],
      ),
      side: guide,
      sideShare: MotionGuideTile.share,
    );
  }
}

/// Moving: one message at a time over the count.
class MotionMovingPanel extends StatelessWidget {
  const MotionMovingPanel({
    super.key,
    required this.controller,
    required this.lost,
    required this.tip,
    required this.guide,
  });

  final MotionRoutineController controller;

  /// Set while too little of the body is in view to count.
  final MotionMessage? lost;

  /// Newer than the cue of [controller] when it is set.
  final MotionMessage? tip;
  final Widget guide;

  @override
  Widget build(BuildContext context) {
    final LiveExerciseCue? cue = controller.cue;
    final int count = controller.completedRepetitions;
    final int target = controller.targetRepetitions;
    final MotionMessage? message =
        lost ??
        tip ??
        (cue != null
            ? MotionMessage.fromCue(cue)
            : controller.isNearTimeLimit
            ? motionEndsSoon
            : null);
    final Widget number = MotionBigNumber(
      value: count,
      target: target,
      label: '$count of $target repetitions',
    );
    return MotionSessionPanel(
      headline: message != null
          ? MotionMessageBand(message: message)
          : MotionPlainHeadline(
              text: count == 0
                  ? 'Follow the guide'
                  : controller.currentExercise.shortTitle,
              isSpoken: true,
            ),
      status: lost?.detail == null
          ? number
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Flexible(child: number),
                const SizedBox(height: 4),
                // The band above says it to a screen reader.
                ExcludeSemantics(
                  child: Text(
                    lost!.detail!,
                    style: Theme.of(context).textTheme.titleSmall!.copyWith(
                      color: Colors.white.withValues(alpha: 0.9),
                      height: 1.15,
                    ),
                  ),
                ),
              ],
            ),
      side: guide,
      sideShare: MotionGuideTile.share,
    );
  }
}

/// A rest: the seconds left. The picture shows the exercise after it.
class MotionRestPanel extends StatelessWidget {
  const MotionRestPanel({
    super.key,
    required this.controller,
    required this.exercise,
  });

  final MotionRoutineController controller;

  /// The exercise that comes next.
  final MotionExerciseDefinition exercise;

  @override
  Widget build(BuildContext context) {
    final int seconds = controller.restRemainingSeconds.ceil();
    return MotionSessionPanel(
      headline: const MotionPlainHeadline(text: 'Rest', isSpoken: true),
      status: MotionBigNumber(
        value: seconds,
        unit: seconds == 1 ? 'second' : 'seconds',
        label: seconds == 1
            ? '1 second of rest left'
            : '$seconds seconds of rest left',
      ),
      // How to set up is said when the rest is over. Here it can be read
      // early, and without the voice.
      side: Align(
        alignment: AlignmentDirectional.centerStart,
        child: MotionFittedText(
          exercise.setupHint,
          maximumSize: MediaQuery.textScalerOf(context).scale(18),
          style: Theme.of(context).textTheme.titleSmall!.copyWith(
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
      ),
      sideShare: 48,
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
        words: completed ? 'Done' : 'Ended',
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
class MotionPauseButton extends StatelessWidget {
  const MotionPauseButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MotionRoundButton(
    icon: AppIcons.pause,
    label: 'Pause session',
    color: motionAction,
    dimension: MotionPictureControls.height,
    onPressed: onPressed,
  );
}
