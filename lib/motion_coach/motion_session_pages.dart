import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../widgets/adaptive_layout.dart';
import 'figure/figure_timing.dart';
import 'figure/motion_figure.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_routine_controller.dart';
import 'motion_session_message.dart';
import 'motion_session_notices.dart';
import 'motion_session_panel.dart';
import 'motion_session_stage.dart';
import 'motion_session_words.dart';

/// Why the camera shows nothing during a pause, or that it is still on.
enum MotionPauseCamera {
  /// The camera is on and holds the recording for a while.
  holdsRecording,
  off,

  /// It turned off by itself, because the pause was long.
  turnedOff,
}

/// A session that waits for the person.
///
/// It keeps the count where it can be read from a chair, says whether the
/// repetitions are stored, and then what the camera does.
class MotionPausedPage extends StatelessWidget {
  const MotionPausedPage({
    super.key,
    required this.controller,
    required this.isExercise,
    required this.camera,
    required this.lostVideo,
    required this.isSaved,
    required this.isSpeechOn,
    required this.onSpeech,
    required this.onClose,
    required this.onResume,
    required this.onEnd,
    required this.onLeave,
  });

  final MotionRoutineController controller;

  /// True for a single recorded exercise, false for a routine.
  final bool isExercise;
  final MotionPauseCamera camera;

  /// Whether a recording was deleted because the camera turned off.
  final bool lostVideo;

  /// Whether every repetition so far is stored on this device.
  final bool isSaved;
  final bool isSpeechOn;
  final VoidCallback onSpeech;
  final VoidCallback onClose;
  final VoidCallback onResume;

  /// Ends the session with its results. [onLeave] ends one without any.
  final VoidCallback onEnd;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final int all = controller.repSerial;
    final int done = controller.completedRepetitions;
    final int target = controller.targetRepetitions;
    final TextStyle body = theme.bodyLarge!.copyWith(
      color: Colors.white.withValues(alpha: 0.92),
    );
    return MotionStillPage(
      onClose: onClose,
      end: MotionVoiceButton(isOn: isSpeechOn, onPressed: onSpeech),
      actions: <Widget>[
        MotionCapsuleButton(label: 'Resume session', onPressed: onResume),
        MotionCapsuleButton(
          label: all == 0
              ? 'End session'
              : isExercise
              ? 'End session and view results'
              : 'End session and save results',
          isPrimary: false,
          onPressed: all == 0 ? onLeave : onEnd,
        ),
      ],
      children: <Widget>[
        const MotionNotice(
          title: 'Session paused',
          body: 'Take a break for as long as you need.',
        ),
        if (all > 0) ...<Widget>[
          const SizedBox(height: 28),
          Semantics(
            label:
                '${isExercise ? '' : '${controller.currentExercise.shortTitle}. '}'
                '${countOf(done, target)}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (!isExercise)
                  Text(
                    controller.currentExercise.shortTitle,
                    style: theme.titleLarge!.copyWith(color: Colors.white),
                  ),
                Text(
                  '$done',
                  textScaler: TextScaler.noScaling,
                  style: theme.displayLarge!.copyWith(
                    color: Colors.white,
                    fontSize: 112,
                    height: 1.05,
                    letterSpacing: -3,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  countOf(done, target).substring('$done '.length),
                  style: theme.headlineSmall!.copyWith(color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (isSaved) ...<Widget>[
                const Icon(AppIcons.checkCircle, size: 26, color: motionFollow),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  isSaved
                      ? 'Saved on this device.'
                      : 'Kept while ParkiWell stays open.',
                  style: body,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 28),
        _CameraNote(
          title: switch (camera) {
            MotionPauseCamera.holdsRecording => 'Recording is paused.',
            MotionPauseCamera.off => 'The camera is off.',
            MotionPauseCamera.turnedOff => 'The camera turned off.',
          },
          body: _cameraText(all),
        ),
      ],
    );
  }

  String? _cameraText(int repetitions) {
    final String kept = switch (repetitions) {
      0 => '',
      1 => ' Your repetition is kept.',
      _ => ' Your repetitions are kept.',
    };
    if (camera == MotionPauseCamera.holdsRecording) {
      return repetitions == 0
          ? 'After 2 minutes, the camera turns off and this video is deleted.'
          : '${kept.trim()} After 2 minutes, the camera turns off and this '
                'video is deleted.';
    }
    if (!isExercise) return null;
    return <String>[
      if (lostVideo) 'Your video was deleted.$kept',
      "There's no video of this session, so your report will show "
          'measurements only.',
    ].join(' ');
  }
}

/// What the camera does while nobody exercises.
class _CameraNote extends StatelessWidget {
  const _CameraNote({required this.title, this.body});

  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    return _Note(
      icon: AppIcons.camera,
      children: <Widget>[
        Text(title, style: theme.titleMedium!.copyWith(color: Colors.white)),
        if (body case final String body)
          Text(
            body,
            style: theme.bodyMedium!.copyWith(
              color: Colors.white.withValues(alpha: 0.92),
            ),
          ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.children});

  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: motionSheet,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icon, size: 26, color: motionFollow),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The time between two exercises. It has no end of its own.
class MotionRestPage extends StatelessWidget {
  const MotionRestPage({
    super.key,
    required this.controller,
    required this.isCameraOn,
    required this.isSpeechOn,
    required this.onSpeech,
    required this.onClose,
    required this.onReady,
    required this.onSkip,
  });

  final MotionRoutineController controller;
  final bool isCameraOn;
  final bool isSpeechOn;
  final VoidCallback onSpeech;
  final VoidCallback onClose;
  final VoidCallback onReady;
  final VoidCallback onSkip;

  /// How many exercises from the next one on have its position.
  int get _followers {
    final Iterable<MotionExerciseDefinition> coming = controller.routine.steps
        .skip(controller.stepIndex + 1)
        .map((step) => motionExerciseById(step.exerciseId));
    bool sits(MotionExerciseDefinition exercise) =>
        exercise.equipment == MotionEquipment.chair;
    final bool first = sits(coming.first);
    return coming.takeWhile((exercise) => sits(exercise) == first).length;
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final MotionExerciseDefinition next = controller.upcomingExercise!;
    final String? change = positionChange(
      controller.currentExercise,
      next,
      followers: _followers,
    );
    final Size page = MediaQuery.sizeOf(context);
    final TextStyle body = theme.bodyLarge!.copyWith(
      color: Colors.white.withValues(alpha: 0.92),
    );
    return MotionStillPage(
      onClose: onClose,
      notes: <Widget>[
        MotionRoutineProgress(
          current: controller.stepIndex + 2,
          total: controller.stepCount,
        ),
      ],
      end: MotionVoiceButton(isOn: isSpeechOn, onPressed: onSpeech),
      actions: <Widget>[
        MotionCapsuleButton(label: "I'm ready", onPressed: onReady),
        MotionCapsuleButton(
          label: 'Skip this exercise',
          isPrimary: false,
          onPressed: onSkip,
        ),
      ],
      children: <Widget>[
        Semantics(
          header: true,
          liveRegion: !MotionSpokenAloud.of(context),
          child: Text(
            'Rest',
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.3),
            style: theme.displaySmall!.copyWith(
              color: Colors.white,
              fontSize: 60,
              height: 1.05,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text("Continue when you're ready.", style: body),
        const SizedBox(height: 18),
        if (change != null) ...<Widget>[
          _Note(
            icon: AppIcons.info,
            children: <Widget>[
              Text(
                change,
                style: theme.titleMedium!.copyWith(color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        if (!usesLargeText(context)) ...<Widget>[
          SizedBox(
            height: (page.shortestSide * 0.52).clamp(120, 320),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: motionRaised,
                borderRadius: BorderRadius.circular(28),
              ),
              child: ExcludeSemantics(
                child: MotionMovingFigure(
                  key: ValueKey<String>(next.exerciseId),
                  exercise: next,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Semantics(
          header: true,
          child: WholeWordText(
            'Next: ${next.shortTitle}',
            style: theme.headlineMedium!.copyWith(color: Colors.white),
          ),
        ),
        const SizedBox(height: 6),
        Text('${next.movement} ${next.finish}', style: body),
        const SizedBox(height: 14),
        Text(
          !isCameraOn
              ? 'The camera is off. "I\'m ready" turns it on again.'
              : controller.seesHands
              ? 'Raise one hand or tap "I\'m ready".'
              : 'Tap "I\'m ready" to continue.',
          style: theme.titleMedium!.copyWith(color: Colors.white),
        ),
      ],
    );
  }
}

/// The figure that shows an exercise again and again, with nothing to operate.
/// Reduce Motion shows its farthest point.
class MotionMovingFigure extends StatefulWidget {
  const MotionMovingFigure({super.key, required this.exercise});

  final MotionExerciseDefinition exercise;

  @override
  State<MotionMovingFigure> createState() => _MotionMovingFigureState();
}

class _MotionMovingFigureState extends State<MotionMovingFigure> {
  late final FigureClock _clock = FigureClock(
    alternates: widget.exercise.goingOutOther != widget.exercise.goingOut,
  );

  @override
  Widget build(BuildContext context) {
    final bool isStill =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    _clock.run(!isStill);
    return isStill
        ? MotionFigure.still(exercise: widget.exercise)
        : MotionFigure(exercise: widget.exercise, moment: _clock.moment);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }
}
