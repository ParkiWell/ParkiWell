import 'package:flutter/material.dart';

import '../Manage/dose_history_screen.dart';
import '../services/today_plan.dart';
import '../settings/reminder_state.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/app_page.dart';

/// Stands under the medication card for a person who put medications first: the
/// doses still to come today, the dose history, and the reminders.
class MedicationRows extends StatelessWidget {
  const MedicationRows({super.key, required this.later});

  /// The doses of today that are not due yet.
  final List<PlannedDose> later;

  @override
  Widget build(BuildContext context) {
    final times = {for (final dose in later) clockTime(context, dose.slot!)};
    return GroupedSection(
      children: [
        GroupedRow(
          title: 'Later today',
          subtitle: times.isEmpty
              ? 'No more doses scheduled'
              : joinWords([...times]),
        ),
        GroupedRow(
          title: 'Dose history',
          onTap: () {
            HapticUtils.lightImpact();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const DoseHistoryScreen(),
              ),
            );
          },
        ),
        const RemindersRow(),
      ],
    );
  }
}
