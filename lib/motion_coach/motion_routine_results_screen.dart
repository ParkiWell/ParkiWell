import 'package:flutter/material.dart';

import '../services/cloud_backend_service.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/silk.dart';
import 'motion_ai_summary_card.dart';
import 'motion_coach_layout.dart';
import 'motion_coach_preferences.dart';
import 'motion_feedback_copy.dart';
import 'motion_reference_library.dart';
import 'motion_routine_exercise_result.dart';
import 'motion_session_history.dart';

/// The results of a routine: what the person did, one thing for next time,
/// and each exercise.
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
    final List<MapEntry<String, int>> guidance = guidanceCounts(record.steps);
    final String? next =
        record.focusAreas.firstOrNull ??
        (guidance.isEmpty ? null : 'Try to ${guidance.first.key}.');
    // The one thing for next time is not repeated in the list under it.
    final List<String> alsoNext = record.focusAreas.skip(1).toList();
    return AppPage(
      title: record.routineId.startsWith('check:')
          ? 'Motion check'
          : 'Routine summary',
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
            const SizedBox(height: 26),
            _Score(record: record, trend: _trendDelta),
            if (next != null) ...<Widget>[
              const SizedBox(height: 28),
              Reveal(
                delay: const Duration(milliseconds: 140),
                child: _NextTime(sentence: next),
              ),
            ],
            if (record.strengths.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpace.section),
              const SectionHeading(title: 'What went well'),
              const SizedBox(height: 10),
              for (final String line in record.strengths)
                _Line(icon: AppIcons.checkCircle, text: line),
            ],
            if (alsoNext.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpace.section),
              const SectionHeading(title: 'Also worth a try'),
              const SizedBox(height: 10),
              for (final String line in alsoNext)
                _Line(icon: AppIcons.forward, text: line),
            ],
            if (record.steps.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpace.section),
              GroupedSection(
                header: 'Each exercise',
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
              const SizedBox(height: AppSpace.section),
              const SectionHeading(title: 'What the coach said'),
              const SizedBox(height: 10),
              for (final MapEntry<String, int> entry in guidance)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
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
            const SizedBox(height: AppSpace.section),
            Text(
              saved ? 'Saved on this device' : 'Not saved',
              style: text.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              saved
                  ? 'Your movement results are stored on this device. Account '
                        'backup syncs your results when enabled and signed in.'
                  : 'This summary could not be written to your history. It '
                        'will be gone when you leave this screen.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 14),
            Text(
              'Use these camera measurements as movement feedback. A score is '
              'not a diagnosis. Stay within a comfortable range and stop if '
              'you feel pain, dizziness, or discomfort.',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

String _capitalized(String text) =>
    '${text[0].toUpperCase()}${text.substring(1)}';

/// What the person did, in one large sentence.
class _Done extends StatelessWidget {
  const _Done({required this.title, required this.record});

  final String title;
  final MotionSessionRecord record;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final int count = record.completedRepetitions;
    final String exercises = record.totalSteps == 1
        ? record.assessedSteps == 1
              ? '1 exercise measured'
              : 'The exercise was not measured'
        : '${record.assessedSteps} of ${record.totalSteps} exercises measured';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: text.titleMedium?.copyWith(color: context.colors.primary),
        ),
        const SizedBox(height: 4),
        Semantics(
          header: true,
          child: Text(
            count == 0
                ? 'No movements counted this time'
                : 'You did $count ${count == 1 ? 'movement' : 'movements'}',
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.35),
            style: text.headlineLarge,
          ),
        ),
        const SizedBox(height: 8),
        Text(exercises, style: text.bodyLarge),
        if (record.endedEarly)
          Text(
            'Ended early. This summary reflects the movements you did.',
            style: text.bodyLarge,
          ),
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
    final TextTheme text = Theme.of(context).textTheme;
    final double? score = record.overallScore;
    if (score == null) {
      return Text(
        record.assessedSteps > 0
            ? 'Measured without a score. Motion checks report evidence only.'
            : 'Not enough was visible to score this session',
        style: text.titleMedium,
      );
    }
    final double? delta = trend;
    final Widget number = Text(
      '${score.round()}',
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
      style: text.displayLarge?.copyWith(
        fontSize: 76,
        height: 1,
        color: context.colors.primary,
      ),
    );
    final Widget meaning = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(scoreMeaning(score), style: text.titleMedium),
        Text('Movement score out of 100', style: text.bodyMedium),
        if (delta != null)
          Text(
            delta.abs() < 1
                ? 'Close to your recent average for this routine.'
                : '${delta.abs().round()} points '
                      '${delta > 0 ? 'above' : 'below'} your recent average '
                      'for this routine.',
            style: text.bodyMedium,
          ),
      ],
    );
    // Large text needs the full width under the number.
    if (MediaQuery.textScalerOf(context).scale(10) > 14) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[number, const SizedBox(height: 6), meaning],
      );
    }
    return Row(
      children: <Widget>[
        number,
        const SizedBox(width: 18),
        Expanded(child: meaning),
      ],
    );
  }
}

/// The most useful thing to work on, on the only bright surface of the page.
class _NextTime extends StatelessWidget {
  const _NextTime({required this.sentence});

  final String sentence;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return HeroSurface(
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(
                'Next time',
                style: text.titleMedium?.copyWith(color: Colors.white),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              sentence,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.5),
              style: text.headlineSmall?.copyWith(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(
          icon,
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
