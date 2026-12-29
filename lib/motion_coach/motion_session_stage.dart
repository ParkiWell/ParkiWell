import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show ReferenceMotion;

import '../theme/app_icons.dart';
import 'motion_capture_driver.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_routine_controller.dart';
import 'motion_session_gauge.dart';
import 'motion_skeleton_overlay.dart';

/// The live camera with the tracked joints over it.
class MotionCameraView extends StatelessWidget {
  const MotionCameraView({
    super.key,
    required this.driver,
    required this.controller,
    required this.exercise,
  });

  final MotionCaptureDriver driver;
  final MotionRoutineController controller;
  final MotionExerciseDefinition exercise;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Front camera',
    image: true,
    child: MotionCameraBackdrop(
      aspectRatio: driver.aspectRatio,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Each boundary keeps the joints and the picture from repainting
          // each other.
          RepaintBoundary(
            child: ExcludeSemantics(child: driver.buildPreview()),
          ),
          RepaintBoundary(
            child: MotionSkeletonOverlay(
              frame: controller.skeleton,
              mirrored: true,
              emphasized: exercise.activeLandmarks,
            ),
          ),
        ],
      ),
    ),
  );
}

/// The guide in place of the camera: while it opens, and during a rest.
class MotionGuideStage extends StatelessWidget {
  const MotionGuideStage({
    super.key,
    required this.exercise,
    required this.library,
    required this.isNext,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary library;

  /// Introduces the exercise as the next one, with how to set up for it.
  final bool isNext;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      36,
      MotionGaugeRing.topInset(context) + (isNext ? 92 : 26),
      36,
      MotionGaugeRing.inset + 22,
    ),
    child: LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        // A short, wide window has room for the name alone.
        if (isNext && box.maxHeight <= 220) return _name(context);
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: ExcludeSemantics(
                child: MotionReferenceView(
                  key: ValueKey<String>(exercise.exerciseId),
                  exercise: exercise,
                  library: library,
                  preferFigure: true,
                ),
              ),
            ),
            if (isNext)
              ..._introduction(context, withHint: box.maxHeight > 300),
          ],
        );
      },
    ),
  );

  Widget _name(BuildContext context) => Semantics(
    header: true,
    child: Center(
      child: MotionFittedText(
        'Next: ${exercise.shortTitle}',
        maximumSize: motionHeadlineSize(context),
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.headlineLarge!.copyWith(color: Colors.white),
      ),
    ),
  );

  /// The setup hint is left out where it would not fit. It is spoken at the
  /// start of the rest either way.
  List<Widget> _introduction(BuildContext context, {required bool withHint}) {
    final TextTheme theme = Theme.of(context).textTheme;
    // The words share a picture of a fixed height with the figure.
    final TextScaler scaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.3);
    return <Widget>[
      const SizedBox(height: 10),
      Semantics(
        header: true,
        child: Text(
          'Next: ${exercise.shortTitle}',
          textAlign: TextAlign.center,
          textScaler: scaler,
          style: theme.headlineLarge!.copyWith(color: Colors.white),
        ),
      ),
      if (withHint) ...<Widget>[
        const SizedBox(height: 6),
        Text(
          exercise.setupHint,
          textAlign: TextAlign.center,
          textScaler: scaler,
          style: theme.bodyLarge!.copyWith(
            color: Colors.white.withValues(alpha: 0.88),
          ),
        ),
      ],
    ];
  }
}

/// The guide as a small moving picture in the corner. A tap makes it fill
/// the picture, with the instructions, and another tap puts it back.
class MotionGuideTile extends StatelessWidget {
  const MotionGuideTile({
    super.key,
    required this.exercise,
    required this.library,
    required this.isLarge,
    required this.onTap,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary library;
  final bool isLarge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    // The words lie over the camera picture, inside the frame of the ring.
    final TextScaler scaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.35);
    return Semantics(
      button: true,
      label: isLarge ? 'Make the guide smaller' : 'Make the guide larger',
      onTap: onTap,
      child: Material(
        color: motionNight.withValues(alpha: isLarge ? 0.96 : 0.9),
        borderRadius: BorderRadius.circular(isLarge ? 32 : 22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          excludeFromSemantics: true,
          child: Padding(
            padding: EdgeInsets.all(isLarge ? 20 : 8),
            child: Column(
              children: <Widget>[
                Expanded(
                  child: ExcludeSemantics(
                    child: MotionReferenceView(
                      key: ValueKey<String>(exercise.exerciseId),
                      exercise: exercise,
                      library: library,
                      preferFigure: true,
                    ),
                  ),
                ),
                if (!isLarge)
                  // The tile keeps one size, so its label does too.
                  ExcludeSemantics(
                    child: Text(
                      'Guide',
                      textScaler: TextScaler.noScaling,
                      style: theme.labelMedium!.copyWith(color: Colors.white),
                    ),
                  )
                else
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: <Widget>[
                          const SizedBox(height: 12),
                          Text(
                            exercise.instructions,
                            textAlign: TextAlign.center,
                            textScaler: scaler,
                            style: theme.titleLarge!.copyWith(
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            guideSource(library, exercise),
                            textAlign: TextAlign.center,
                            textScaler: scaler,
                            style: theme.bodyMedium!.copyWith(
                              color: Colors.white.withValues(alpha: 0.86),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the range and pace of the guide come from.
String guideSource(
  MotionReferenceLibrary library,
  MotionExerciseDefinition exercise,
) =>
    ReferenceMotion.fromTemplate(
      library.template(exercise.exerciseId),
    ).isMeasured
    ? "The guide's range and pace were measured from a video of an instructor."
    : "The guide's range and pace come from a movement model, which is less "
          'precise than measurements of an instructor.';

/// Says whether the session is being recorded, in one quiet line.
class MotionRecordingNote extends StatelessWidget {
  const MotionRecordingNote({super.key, required this.isRecording});

  final bool isRecording;

  @override
  Widget build(BuildContext context) => _TopNote(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isRecording ? const Color(0xFFFF6B6B) : null,
            border: isRecording
                ? null
                : Border.all(color: Colors.white, width: 2),
          ),
          child: const SizedBox.square(dimension: 11),
        ),
        const SizedBox(width: 9),
        Flexible(
          child: Text(
            isRecording ? 'Recording' : 'Not recording',
            semanticsLabel: isRecording ? 'Recording on this device' : null,
          ),
        ),
      ],
    ),
  );
}

/// How far a routine or a tutorial has come, as one bar per part.
class MotionRoutineProgress extends StatelessWidget {
  const MotionRoutineProgress({
    super.key,
    required this.current,
    required this.total,
    this.part = 'Exercise',
  });

  /// Position of the part in view, starting at 1.
  final int current;
  final int total;

  /// What one part is called.
  final String part;

  @override
  Widget build(BuildContext context) => _TopNote(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('$part $current of $total'),
        const SizedBox(height: 7),
        ExcludeSemantics(
          child: Row(
            children: <Widget>[
              for (int index = 1; index <= total; index += 1) ...<Widget>[
                if (index > 1) const SizedBox(width: 5),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: index <= current
                          ? motionFollow
                          : Colors.white.withValues(alpha: 0.32),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: const SizedBox(height: 5),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _TopNote extends StatelessWidget {
  const _TopNote({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // The note lies over the camera picture and must not cover the person.
    maxScaleFactor: 1.3,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: motionNight.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: DefaultTextStyle.merge(
          style: Theme.of(
            context,
          ).textTheme.labelMedium!.copyWith(color: Colors.white),
          child: child,
        ),
      ),
    ),
  );
}

/// The end of a session: everything counted, inside a closed ring.
class MotionTotal extends StatelessWidget {
  const MotionTotal({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    return Center(
      child: Semantics(
        label: count == 1 ? '1 repetition' : '$count repetitions',
        excludeSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '$count',
              textScaler: TextScaler.noScaling,
              style: theme.displayLarge!.copyWith(
                color: Colors.white,
                fontSize: 176,
                height: 1,
                letterSpacing: -6,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              count == 1 ? 'repetition' : 'repetitions',
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.3),
              style: theme.headlineMedium!.copyWith(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

/// The seconds before a session starts by itself, over the picture.
class MotionCountdownNumber extends StatelessWidget {
  const MotionCountdownNumber({super.key, required this.value});

  final int value;

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      liveRegion: true,
      label: 'Starting in $value',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: motionNight.withValues(alpha: 0.88),
          shape: BoxShape.circle,
        ),
        child: SizedBox.square(
          dimension: 196,
          child: Center(
            child: Text(
              '$value',
              textScaler: TextScaler.noScaling,
              style: Theme.of(context).textTheme.displayLarge!.copyWith(
                color: Colors.white,
                fontSize: 140,
                height: 1,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The close button of a session.
class MotionCloseButton extends StatelessWidget {
  const MotionCloseButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => MotionRoundButton(
    icon: AppIcons.close,
    label: 'Close session',
    color: motionNight.withValues(alpha: 0.86),
    onPressed: onPressed,
  );
}

/// The row over the top of the picture: close, one note, and the guide.
class MotionSessionTopBar extends StatelessWidget {
  const MotionSessionTopBar({
    super.key,
    required this.onClose,
    required this.note,
    required this.guide,
    required this.guideIsLarge,
  });

  final VoidCallback? onClose;
  final Widget? note;
  final Widget? guide;
  final bool guideIsLarge;

  static const double _tileRatio = 0.78;

  @override
  Widget build(BuildContext context) {
    final bool still = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MotionGaugeRing.inset + 18,
        MotionGaugeRing.topInset(context) + 26,
        MotionGaugeRing.inset + 18,
        MotionGaugeRing.inset + 18,
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final double height = (box.maxHeight * 0.26).clamp(96.0, 190.0);
          final Size tile = guideIsLarge
              ? box.biggest
              : Size(height * _tileRatio, height);
          return Stack(
            children: <Widget>[
              Positioned(
                left: 0,
                top: 0,
                right: guide == null ? 0 : height * _tileRatio + 12,
                // With no guide beside it, the note has room next to the
                // button and leaves the picture free.
                child: Flex(
                  direction: guide == null ? Axis.horizontal : Axis.vertical,
                  crossAxisAlignment: guide == null
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    MotionCloseButton(onPressed: onClose),
                    if (note != null) ...<Widget>[
                      const SizedBox.square(dimension: 10),
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 240),
                          child: note,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (guide != null)
                AnimatedPositioned(
                  duration: Duration(milliseconds: still ? 0 : 260),
                  curve: Curves.easeOutCubic,
                  right: 0,
                  top: 0,
                  width: tile.width,
                  height: tile.height,
                  child: guide!,
                ),
            ],
          );
        },
      ),
    );
  }
}
