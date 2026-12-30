import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_routine_save.dart';

/// An exercise without the camera: the demonstration to follow, and a button
/// that adds it to the practice history.
class MotionManualPage extends StatefulWidget {
  const MotionManualPage({super.key, required this.exercise, this.library});

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary? library;

  @override
  State<MotionManualPage> createState() => _MotionManualPageState();
}

class _MotionManualPageState extends State<MotionManualPage> {
  bool _saving = false;

  Future<void> _complete() async {
    if (_saving) return;
    setState(() => _saving = true);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    final String id;
    try {
      id = await logManualExercise(widget.exercise);
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Practice could not be saved', error, stackTrace);
      if (!mounted) return;
      setState(() => _saving = false);
      showAppMessage(context, "Couldn't save this exercise. Try again.");
      return;
    }
    HapticUtils.success();
    if (mounted) navigator.pop();
    showAppMessageOn(
      messenger,
      '${widget.exercise.shortTitle} added to your practice history',
      onUndo: () => unawaited(_undo(messenger, id, widget.exercise)),
    );
  }

  static Future<void> _undo(
    ScaffoldMessengerState messenger,
    String id,
    MotionExerciseDefinition exercise,
  ) async {
    try {
      await Singleton().deleteRecoverySessionById(id);
      HapticUtils.mediumImpact();
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Practice could not be removed', error, stackTrace);
      HapticUtils.error();
      if (!messenger.mounted) return;
      showAppMessageOn(
        messenger,
        "Couldn't undo. ${exercise.shortTitle} is still in your practice "
        'history.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final MotionExerciseDefinition exercise = widget.exercise;
    final double height =
        (MediaQuery.sizeOf(context).height *
                (usesLargeText(context) ? 0.24 : 0.34))
            .clamp(150.0, 560.0);
    final Widget page = AppPage(
      title: exercise.shortTitle,
      dock: ModernButton(
        text: 'Mark as complete',
        onPressed: () => unawaited(_complete()),
      ),
      body: MotionScreenScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.hero),
              child: ColoredBox(
                color: motionStageBlue,
                child: SizedBox(
                  height: height,
                  child: Semantics(
                    image: true,
                    label: 'Demonstration of ${exercise.shortTitle}',
                    child: MotionReferenceView(
                      exercise: exercise,
                      library: widget.library,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpace.s6),
            MetadataLine(<String>[
              exercise.postureLabel,
              ...exercise.rowFacts,
            ], style: text.bodyLarge),
            const SizedBox(height: AppSpace.s4),
            Text(exercise.instructions, style: text.bodyLarge),
            const SizedBox(height: AppSpace.s3),
            Text(
              "Follow along at your own pace. Repetitions won't be counted. "
              'When you finish, mark the exercise as complete to add it to '
              'your practice history.',
              style: text.bodyLarge,
            ),
            const SizedBox(height: AppSpace.s3),
            Text(
              exercise.posture == MotionExercisePosture.standing
                  ? 'Keep a hand near something stable, and ask someone to '
                        'stay close if you feel unsteady. Stop if you feel '
                        'pain, dizziness, or shortness of breath.'
                  : 'Stop if you feel pain, dizziness, or shortness of '
                        'breath.',
              style: text.bodyMedium,
            ),
          ],
        ),
      ),
    );
    // The page closes itself after the save. A person who goes back meanwhile
    // would leave the page below it as well.
    return PopScope<Object?>(canPop: !_saving, child: page);
  }
}
