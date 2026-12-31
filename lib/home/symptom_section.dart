import 'package:flutter/material.dart';

import '../Manage/symptom_shortcuts.dart';
import '../services/saved_symptom.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;

/// What Home leads with when symptoms come first: the shortcuts to a new entry,
/// and the way to the history with the latest entry of today.
class SymptomSection extends StatelessWidget {
  const SymptomSection({
    super.key,
    required this.latestToday,
    required this.onOpenHistory,
  });

  final SavedSymptom? latestToday;
  final VoidCallback onOpenHistory;

  String _latest(BuildContext context) {
    final latest = latestToday;
    if (latest == null) return 'No symptoms recorded today';
    // The note stays in the history.
    return [
      'Latest: ${latest.title}',
      latest.severity.phrase,
      if (latest.at case final at?) clockTime(context, at),
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionHeading(title: 'Log a symptom'),
      const SizedBox(height: AppSpace.heading),
      const SymptomShortcuts(),
      const SizedBox(height: AppSpace.s2),
      CanvasRow(
        title: 'Symptom history',
        subtitle: _latest(context),
        onTap: onOpenHistory,
      ),
    ],
  );
}
