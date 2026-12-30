import 'package:flutter/material.dart';

import '../Manage/dose_days_chart.dart';
import '../services/care_focus.dart';
import '../services/symptom_trend.dart' show dayCount, distinctDays, entryCount;
import '../services/today_plan.dart';
import '../utils/app_tab.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/weekly_goal.dart' show goalStatus;

/// This week in one short row for each area. A row opens the full view.
class WeekRows extends StatelessWidget {
  const WeekRows({
    super.key,
    required this.areas,
    required this.plan,
    required this.symptoms,
    required this.now,
    required this.onOpen,
  });

  /// The areas in the order of the saved priorities.
  final List<CareFocus> areas;
  final TodayPlan plan;

  /// When each symptom entry of this week was made.
  final List<DateTime> symptoms;
  final DateTime now;
  final ValueChanged<TabView> onOpen;

  static String _practice(int done, int goal) =>
      done == 0 && goal == 0 ? 'No sessions completed' : goalStatus(done, goal);

  (String title, String facts, TabView view)? _wordsOf(CareFocus area) =>
      switch (area) {
        CareFocus.medications =>
          !plan.hasMedications &&
                  plan.doseWeek.every((day) => day.doses.isEmpty)
              ? null
              : (
                  'Doses',
                  DoseDaysChart.totals(plan.doseWeek, now).join(', '),
                  TabView.medications,
                ),
        CareFocus.symptoms => (
          'Symptoms',
          switch (symptoms.length) {
            0 => 'No symptom entries',
            1 => '1 entry',
            final count =>
              '${entryCount(count)} on ${dayCount(distinctDays(symptoms))}',
          },
          TabView.symptoms,
        ),
        CareFocus.movement => (
          'Movement practice',
          _practice(plan.week.movementDone, plan.week.movementGoal),
          TabView.practicePlan,
        ),
        CareFocus.speech => (
          'Speech practice',
          _practice(plan.week.speechDone, plan.week.speechGoal),
          TabView.practicePlan,
        ),
      };

  @override
  Widget build(BuildContext context) => GroupedSection(
    header: 'This week',
    children: [
      for (final area in areas)
        if (_wordsOf(area) case (final title, final facts, final view))
          MergeSemantics(
            child: GroupedRow(
              title: title,
              subtitle: facts,
              onTap: () {
                HapticUtils.selectionClick();
                onOpen(view);
              },
            ),
          ),
    ],
  );
}
