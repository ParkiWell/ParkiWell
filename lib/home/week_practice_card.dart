import 'package:flutter/material.dart';

import '../services/practice_week.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart' show GlassSurface;
import '../widgets/weekly_goal.dart';

/// Practice this week against the weekly goals. The card opens Practice.
class WeekPracticeCard extends StatelessWidget {
  final PracticeWeek week;
  final VoidCallback onOpen;

  const WeekPracticeCard({super.key, required this.week, required this.onOpen});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    hint: 'Opens Practice',
    child: GlassSurface(
      onTap: onOpen,
      padding: const EdgeInsets.all(AppSpace.card),
      child: Column(
        children: [
          WeeklyGoalProgress(
            label: 'Movement',
            done: week.movementDone,
            goal: week.movementGoal,
            color: context.colors.movement,
          ),
          const SizedBox(height: AppSpace.card),
          WeeklyGoalProgress(
            label: 'Speech',
            done: week.speechDone,
            goal: week.speechGoal,
            color: context.colors.speech,
          ),
        ],
      ),
    ),
  );
}
