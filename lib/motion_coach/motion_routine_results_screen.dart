import 'package:flutter/material.dart';

import '../services/cloud_backend_service.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/status_card.dart';
import 'motion_ai_summary_card.dart';
import 'motion_coach_layout.dart';
import 'motion_coach_preferences.dart';
import 'motion_reference_library.dart';
import 'motion_routine_exercise_result.dart';
import 'motion_score.dart';
import 'motion_session_history.dart';

/// The results of a routine: what was completed, what to try next, and each
/// exercise.
///
/// Every number is an engine measurement and every sentence is one that the
/// engine or the app's fixed wording provides.
class MotionRoutineResultsScreen extends StatelessWidget {
  /// Takes an already-parsed record on purpose: parsing the raw evaluation
  /// here would repeat, unguarded, exactly the parse the caller just
  /// protected with a try/catch, and crash the results route on the one
  /// input that protection exists for.
  const MotionRoutineResultsScreen({
    super.key,
    required this.title,
    required this.record,
    this.saved = true,
    MotionSessionHistory? history,
    this.library,
  }) : _history = history;

  /// Name of the routine. A full routine description is deliberately not
  /// required, because history entries may outlive the catalog.
  final String title;
  final MotionSessionRecord record;

  /// False when the session finished but could not be written to history.
  final bool saved;

  final MotionSessionHistory? _history;
  final MotionReferenceLibrary? library;

  /// Signed difference between this session's score and the mean of the
  /// most recent previous scored sessions, or null when this is the first.
  double? get _trendDelta {
    final double? score = record.overallScore;
    if (score == null || record.endedEarly) return null;
    final MotionSessionHistory history =
        _history ?? MotionSessionHistory.shared;
    final List<double> previous = <double>[
      for (final MotionSessionRecord entry in history.entries)
        if (entry.routineId == record.routineId &&
            entry.engineVersion == record.engineVersion &&
            entry.completedAt.isBefore(record.completedAt) &&
            !entry.endedEarly &&
            entry.overallScore != null)
          entry.overallScore!,
    ];
    if (previous.isEmpty) return null;
    final List<double> window = previous.take(5).toList(growable: false);
    final double mean =
        window.reduce((double a, double b) => a + b) / window.length;
    return score - mean;
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    const Widget gap = SizedBox(height: AppSpace.section);
    final List<MapEntry<String, int>> guidance = guidanceCounts(record.steps);
    final String? next =
        record.focusAreas.firstOrNull ??
        (guidance.isEmpty
            ? null
            : 'If comfortable, try to ${guidance.first.key}.');
    // The one thing for next time is not repeated in the list under it.
    final List<String> alsoNext = record.focusAreas.skip(1).toList();
    return AppPage(
      title: record.routineId.startsWith('check:')
          ? 'Session results'
          : 'Routine results',
      dock: ModernButton(
        text: 'Done',
        onPressed: () => Navigator.of(context).pop(),
      ),
      body: MotionScreenScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Reveal(
              child: _Done(title: title, record: record),
            ),
            const SizedBox(height: AppSpace.s6),
            _Score(record: record, trend: _trendDelta),
            if (!saved) ...<Widget>[
              const SizedBox(height: AppSpace.s6),
              const StatusCard(
                title: 'Results not saved',
                lines: <String>[
                  "These results couldn't be saved on this device. They will "
                      'be lost when you leave this page.',
                ],
                tone: StatusTone.attention,
                isLive: true,
              ),
            ],
            if (next != null) ...<Widget>[
              gap,
              const SectionHeading(title: 'Suggested focus'),
              const SizedBox(height: AppSpace.heading),
              Text(next, style: text.bodyLarge),
              for (final String line in alsoNext)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.s2),
                  child: Text(line, style: text.bodyLarge),
                ),
            ],
            if (record.strengths.isNotEmpty) ...<Widget>[
              gap,
              const SectionHeading(title: 'What went well'),
              const SizedBox(height: AppSpace.heading),
              for (final String line in record.strengths) _Line(text: line),
            ],
            if (record.steps.isNotEmpty) ...<Widget>[
              gap,
              GroupedSection(
                header: record.steps.length == 1 ? 'Exercise' : 'Exercises',
                children: <Widget>[
                  for (final MotionSessionStep step in record.steps)
                    MotionRoutineExerciseResult(
                      step: step,
                      library: library,
                      startsOpen: record.steps.length == 1,
                    ),
                ],
              ),
            ],
            if (guidance.isNotEmpty) ...<Widget>[
              gap,
              const SectionHeading(title: 'Guidance during the session'),
              const SizedBox(height: AppSpace.heading),
              for (final MapEntry<String, int> entry in guidance)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.s2),
                  child: Text(
                    '${_capitalized(entry.key)}, '
                    '${switch (entry.value) {
                      1 => 'once',
                      2 => 'twice',
                      final int times => '$times times',
                    }}',
                    style: text.bodyLarge,
                  ),
                ),
            ],
            if (saved &&
                record.overallScore != null &&
                MotionCoachPreferences.shared.aiSummaryEnabled &&
                MotionCoachPreferences.shared.syncResultsEnabled &&
                CloudBackendService().hasFullAccount)
              MotionAiSummaryCard(sessionId: record.id),
            gap,
            const SectionHeading(title: 'About these results'),
            const SizedBox(height: AppSpace.heading),
            Text(
              '${record.overallScore == null ? '' : '$movementScoreBasis '}'
              'These results are not a diagnosis. Move within a comfortable '
              'range, and stop if you feel pain, dizziness, or discomfort.',
              style: text.bodyMedium,
            ),
            if (saved) ...<Widget>[
              const SizedBox(height: AppSpace.s4),
              Text(
                'Saved on this device. If you are signed in and result backup '
                'is on, your results are also backed up to your account.',
                style: text.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _capitalized(String text) =>
    '${text[0].toUpperCase()}${text.substring(1)}';

/// What the person completed.
class _Done extends StatelessWidget {
  const _Done({required this.title, required this.record});

  final String title;
  final MotionSessionRecord record;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final int count = record.completedRepetitions;
    final String exercises = switch ((
      record.assessedSteps,
      record.totalSteps,
    )) {
      (_, 1) =>
        record.assessedSteps == 1
            ? '1 exercise measured'
            : 'Exercise not measured',
      (0, _) => 'No exercises measured',
      (final int assessed, final int total) =>
        '$assessed of $total exercises measured',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(header: true, child: Text(title, style: text.headlineLarge)),
        const SizedBox(height: AppSpace.s1),
        Text(
          sessionTimeLabel(context, record.completedAt),
          style: text.bodyMedium,
        ),
        const SizedBox(height: AppSpace.s1),
        MetadataLine(<String>[
          switch (count) {
            0 => 'No repetitions counted',
            1 => '1 repetition',
            _ => '$count repetitions',
          },
          exercises,
        ], style: text.bodyLarge),
        if (record.endedEarly) ...<Widget>[
          const SizedBox(height: AppSpace.s1),
          Text(
            'Ended early. The results include only the repetitions you '
            'completed.',
            style: text.bodyMedium,
          ),
        ],
      ],
    );
  }
}

/// The score with what it means, or why there is none.
class _Score extends StatelessWidget {
  const _Score({required this.record, required this.trend});

  final MotionSessionRecord record;
  final double? trend;

  @override
  Widget build(BuildContext context) {
    final double? score = record.overallScore;
    if (score == null) {
      return Text(
        record.assessedSteps > 0
            ? 'This session was measured without a score.'
            : "There wasn't enough movement data to calculate a score.",
        style: Theme.of(context).textTheme.bodyLarge,
      );
    }
    return MotionScore(
      label: 'Movement match score',
      score: score,
      lines: <String>[
        if (trend case final double delta) _comparedWithRecent(delta),
        movementScoreMeaning,
      ],
    );
  }

  static String _comparedWithRecent(double delta) {
    final int points = delta.abs().round();
    return points == 0
        ? 'This is the same as your recent average for this routine.'
        : 'This is $points ${points == 1 ? 'point' : 'points'} '
              '${delta > 0 ? 'higher' : 'lower'} than your recent average for '
              'this routine.';
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.s2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(
          AppIcons.checkCircle,
          size: scaledIconSize(context, 24),
          color: context.colors.movement,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
        ),
      ],
    ),
  );
}
