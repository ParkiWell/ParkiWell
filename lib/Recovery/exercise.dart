import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart';
import '../motion_coach/motion_exercise_catalog.dart';
import '../services/tutorial_targets.dart';
import '../singleton.dart';
import 'recovery_data.dart';
import 'recovery_library_screen.dart';

/// The library of movement sessions.
class ExerciseScreen extends StatelessWidget {
  const ExerciseScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final singleton = Singleton();
    return RecoveryLibraryScreen(
      kind: PracticeKind.movement,
      title: 'Movement sessions',
      description:
          'Guided videos for mobility, strength, balance, and everyday movement.',
      guideTitle: 'About movement sessions',
      guideBody:
          'Move at a comfortable pace, and stop if you feel pain, dizziness, '
          'or shortness of breath. When you finish a session, mark it as '
          'complete to add it to your history.',
      catalog: singleton.exercises,
      sessionCountForVideo: singleton.exerciseSessionCountForVideo,
      badgeLabelForVideo: (videoId) =>
          motionCoachAvailable && motionExerciseForVideo(videoId) != null
          ? 'Motion Coach available'
          : null,
      firstCardKey: TutorialTargets.firstExerciseCardKey,
    );
  }
}
