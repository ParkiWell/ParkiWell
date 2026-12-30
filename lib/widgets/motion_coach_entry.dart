import 'package:flutter/material.dart';

import '../home/motion_coach_card.dart';
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_coach_home_screen.dart';
import '../motion_coach/motion_exercise_page.dart';
import '../services/practice_suggestion.dart' show CoachPractice;

/// Opens the Motion Coach home, where the device supports it. The control that
/// calls it gives the haptic.
void openMotionCoach(BuildContext context, {bool showsRoutines = false}) {
  if (!motionCoachAvailable) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MotionCoachHomeScreen(showsRoutines: showsRoutines),
    ),
  );
}

/// The Motion Coach card with what the practice records say. Home and Practice
/// both show this one, so a person meets the same object twice.
class MotionCoachEntry extends StatelessWidget {
  const MotionCoachEntry({
    super.key,
    required this.practice,
    this.isFilled = false,
    this.reason,
    this.progress,
  });

  final CoachPractice practice;

  /// See [MotionCoachCard.isFilled].
  final bool isFilled;

  /// See [MotionCoachCard.reason].
  final String? reason;

  /// See [MotionCoachCard.progress].
  final Widget? progress;

  @override
  Widget build(BuildContext context) {
    final next = practice.next;
    return MotionCoachCard(
      isFilled: isFilled,
      // A person who has not started yet has no next exercise to give a
      // reason for.
      reason: next == null ? null : reason,
      progress: progress,
      doneToday: practice.doneToday,
      next: next,
      onOpenNext: next == null
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MotionExercisePage(exercise: next),
              ),
            ),
      onOpenAll: () => openMotionCoach(context),
    );
  }
}
