import 'package:flutter/material.dart';

import '../home/motion_coach_card.dart';
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_coach_home_screen.dart';
import '../motion_coach/motion_exercise_catalog.dart';
import '../motion_coach/motion_exercise_page.dart';
import '../services/practice_suggestion.dart' show suggestExercise;
import '../services/practice_week.dart';
import '../singleton.dart';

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
///
/// It reads the records when it is built. The page that shows it builds it again
/// after they changed.
class MotionCoachEntry extends StatelessWidget {
  const MotionCoachEntry({
    super.key,
    this.isFilled = false,
    this.reason,
    this.progress,
    this.now,
  });

  /// See [MotionCoachCard.isFilled].
  final bool isFilled;

  /// See [MotionCoachCard.reason].
  final String? reason;

  /// See [MotionCoachCard.progress].
  final Widget? progress;

  /// The time on the page that shows the card. Null for the current time.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final sessions = Singleton().recoverySessions;
    final next = hasUsedMotionCoach(sessions)
        ? suggestExercise(sessions).exercise
        : null;
    return MotionCoachCard(
      isFilled: isFilled,
      // A person who has not started yet has no next exercise to give a
      // reason for.
      reason: next == null ? null : reason,
      progress: progress,
      doneToday: motionCoachDoneOn(sessions, now ?? DateTime.now()),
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

bool hasUsedMotionCoach(Iterable<Map<String, dynamic>> sessions) =>
    sessions.any(isMotionCoachSession);

/// The short name of the last Motion Coach exercise or routine on [day], or null
/// without one.
String? motionCoachDoneOn(
  Iterable<Map<String, dynamic>> sessions,
  DateTime day,
) {
  DateTime? latest;
  String? name;
  for (final session in sessions.where(isMotionCoachSession)) {
    final at = DateTime.tryParse('${session['completed_at']}')?.toLocal();
    if (at == null || !DateUtils.isSameDay(at, day)) continue;
    if (latest != null && at.isBefore(latest)) continue;
    latest = at;
    name = motionSessionTitle('${session['title'] ?? ''}');
  }
  return name;
}
