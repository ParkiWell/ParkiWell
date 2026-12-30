import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show ReferenceMotion;

import '../theme/app_icons.dart';
import 'motion_capture_driver.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_routine_controller.dart';
import 'motion_session_cue.dart' show MotionSpokenAloud;
import 'motion_session_gauge.dart';
import 'motion_session_panel.dart' show MotionPictureControls;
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

  /// Introduces the exercise as the next one.
  final bool isNext;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      36,
      MotionGaugeRing.topInset(context) + (isNext ? 92 : 26),
      36,
      // The controls of a rest are at the bottom.
      isNext
          ? MotionPictureControls.inset + MotionPictureControls.height + 6
          : MotionGaugeRing.inset + 22,
    ),
    child: LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        // A short, wide window has room for the name alone.
        if (isNext && box.maxHeight <= 180) return _name(context);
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
            if (isNext) ...<Widget>[
              const SizedBox(height: 10),
              SizedBox(height: 56, child: _name(context)),
            ],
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
        maximumSize: 48,
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.headlineLarge!.copyWith(color: Colors.white),
      ),
    ),
  );
}

/// The guide as a moving picture beside the count. A tap shows or hides the
/// instructions over the camera.
class MotionGuideTile extends StatelessWidget {
  const MotionGuideTile({
    super.key,
    required this.exercise,
    required this.library,
    required this.isOpen,
    required this.onTap,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary library;

  /// Whether the instructions are over the camera now.
  final bool isOpen;
  final VoidCallback onTap;

  /// How much of the row under the picture it takes, in percent.
  static const int share = 56;

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    child: Semantics(
      container: true,
      button: true,
      label: isOpen ? 'Guide, hide instructions' : 'Guide, show instructions',
      child: Material(
        color: motionRaised,
        borderRadius: BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ExcludeSemantics(
            child: MotionReferenceView(
              key: ValueKey<String>(exercise.exerciseId),
              exercise: exercise,
              library: library,
              preferFigure: true,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The instructions over the camera picture, for someone near the phone. The
/// guide goes on moving under it.
class MotionInstructions extends StatelessWidget {
  const MotionInstructions({
    super.key,
    required this.exercise,
    required this.library,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary library;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MotionGaugeRing.inset + 14,
        MotionGaugeRing.topInset(context) + 22,
        MotionGaugeRing.inset + 14,
        MotionGaugeRing.inset + 14,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: motionNight.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(32),
        ),
        child: Padding(
          // Below the close button and above the controls.
          padding: const EdgeInsets.fromLTRB(
            18,
            70,
            18,
            MotionPictureControls.height + 24,
          ),
          child: MediaQuery.withClampedTextScaling(
            // Larger letters would leave one word on a line of this picture.
            maxScaleFactor: 1.6,
            child: SingleChildScrollView(
              child: Column(
                children: <Widget>[
                  Text(
                    exercise.instructions,
                    textAlign: TextAlign.center,
                    style: theme.titleLarge!.copyWith(color: Colors.white),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    guideSource(library, exercise),
                    textAlign: TextAlign.center,
                    style: theme.bodyMedium!.copyWith(
                      color: Colors.white.withValues(alpha: 0.86),
                    ),
                  ),
                ],
              ),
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
    : "The guide's range and pace are estimates.";

/// A red dot while the session is recorded. A session that has no recording
/// says so in words, because that is not what the person expects.
class MotionRecordingNote extends StatelessWidget {
  const MotionRecordingNote({super.key, required this.isRecording});

  final bool isRecording;

  @override
  Widget build(BuildContext context) => isRecording
      ? Semantics(
          label: 'Recording on this device',
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: motionNight.withValues(alpha: 0.86),
            ),
            child: const Padding(
              padding: EdgeInsets.all(10),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFFF6B6B),
                ),
                child: SizedBox.square(dimension: 18),
              ),
            ),
          ),
        )
      : const _TopNote(child: Text('Not recording'));
}

/// Turns the coach's voice on or off without leaving the session.
class MotionVoiceButton extends StatelessWidget {
  const MotionVoiceButton({
    super.key,
    required this.isOn,
    required this.onPressed,
  });

  final bool isOn;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.4,
    child: Semantics(
      container: true,
      button: true,
      toggled: isOn,
      label: 'Spoken feedback',
      excludeSemantics: true,
      onTap: onPressed,
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: motionRaised,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: const StadiumBorder(),
          textStyle: Theme.of(context).textTheme.titleSmall,
        ),
        icon: Icon(isOn ? AppIcons.sound : AppIcons.soundOff, size: 22),
        label: Text(isOn ? 'Voice on' : 'Voice off'),
      ),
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
      liveRegion: !MotionSpokenAloud.of(context),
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

/// Over the top of the picture: close, with a few small notes beside it, and
/// one control in the other corner.
class MotionSessionTopBar extends StatelessWidget {
  const MotionSessionTopBar({
    super.key,
    required this.onClose,
    required this.notes,
    this.end,
  });

  final VoidCallback? onClose;
  final List<Widget> notes;
  final Widget? end;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      MotionGaugeRing.inset + 14,
      MotionGaugeRing.topInset(context) + 24,
      MotionGaugeRing.inset + 14,
      0,
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Flexible(
          fit: end == null ? FlexFit.tight : FlexFit.loose,
          flex: end == null ? 1 : 0,
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              MotionCloseButton(onPressed: onClose),
              for (final Widget note in notes)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: note,
                ),
            ],
          ),
        ),
        if (end case final Widget end) ...<Widget>[
          const SizedBox(width: 10),
          // A narrow picture has less room than the label needs.
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.topEnd,
              child: end,
            ),
          ),
        ],
      ],
    ),
  );
}
