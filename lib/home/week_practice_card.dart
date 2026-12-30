import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart' show GlassSurface;
import '../widgets/weekly_goal.dart';

/// Practice this week against the weekly goals. The card opens Practice.
class WeekPracticeCard extends StatelessWidget {
  final WeekPractice movement;
  final WeekPractice speech;
  final VoidCallback onOpen;

  const WeekPracticeCard({
    super.key,
    required this.movement,
    required this.speech,
    required this.onOpen,
  });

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
            done: movement.done,
            goal: movement.goal,
            color: context.colors.movement,
          ),
          const SizedBox(height: AppSpace.card),
          WeeklyGoalProgress(
            label: 'Speech',
            done: speech.done,
            goal: speech.goal,
            color: context.colors.speech,
          ),
        ],
      ),
    ),
  );
}
