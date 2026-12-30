import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show reasonLowCoverage;

import '../legal/legal_acceptance.dart';
import '../services/cloud_backend_service.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import 'motion_analysis.dart' show motionCoachEngineVersion;
import 'motion_coach_preferences.dart';
import 'motion_exercise_catalog.dart';
import 'motion_score.dart';
import 'motion_session_history.dart';

/// A short summary under the measured results of a routine.
///
/// The text comes from AI when the person allows it and the server could check
/// every statement against its measurement. Otherwise it is written here from
/// the same measurements. The label under it says which of the two it is.
class MotionAiSummaryCard extends StatefulWidget {
  const MotionAiSummaryCard({
    super.key,
    required this.sessionId,
    this.record,
    this.fetch,
  });

  final String sessionId;

  /// The measurements, or null to read them from the history of this device.
  final MotionSessionRecord? record;

  /// Replaced in tests, where no server exists.
  final Future<MotionSummaryReply> Function(String sessionId)? fetch;

  @override
  State<MotionAiSummaryCard> createState() => _MotionAiSummaryCardState();
}

class _MotionAiSummaryCardState extends State<MotionAiSummaryCard> {
  MotionSessionRecord? get _record =>
      widget.record ?? MotionSessionHistory.shared.byId(widget.sessionId);

  /// Null when a generated summary could contradict this page, and then the
  /// measurements are shown at once.
  late final Future<String?>? _generated = _isDescribedAlike(_record)
      ? _fetchWithRetry()
      : null;

  /// Whether the server describes [record] with the numbers of this page.
  ///
  /// An earlier server version counts exercises that were skipped or never
  /// started. Every version reads the scores as they were stored, and this
  /// page computes them again for a session of an earlier engine.
  static bool _isDescribedAlike(MotionSessionRecord? record) =>
      record != null &&
      record.engineVersion == motionCoachEngineVersion &&
      !record.steps.any(
        (step) => switch (record.statusOf(step)) {
          MotionStepStatus.skipped || MotionStepStatus.notStarted => true,
          _ => false,
        },
      );

  /// The session reaches the server through the sync journal, so the first
  /// request usually arrives before it. A few spaced retries cover that delay.
  /// A reply that would not change is not asked for again.
  Future<String?> _fetchWithRetry() async {
    final fetch = widget.fetch ?? CloudBackendService().getMotionSessionSummary;
    for (int attempt = 0; attempt < 3; attempt += 1) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(seconds: 3 * attempt));
      }
      if (!mounted || !MotionCoachPreferences.shared.aiSummaryEnabled) {
        return null;
      }
      final MotionSummaryReply reply = await fetch(widget.sessionId);
      if (reply.text != null || reply.isFinal) return reply.text;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // Withdrawing the consent removes the text from an open page as well.
    listenable: Listenable.merge(<Listenable>[
      MotionCoachPreferences.shared,
      LegalAcceptance.shared,
    ]),
    builder: (BuildContext context, _) =>
        !MotionCoachPreferences.shared.aiSummaryEnabled
        ? const SizedBox.shrink()
        : FutureBuilder<String?>(future: _generated, builder: _buildSummary),
  );

  Widget _buildSummary(BuildContext context, AsyncSnapshot<String?> snapshot) {
    final TextTheme text = Theme.of(context).textTheme;
    final String? generated = snapshot.data;
    final bool isWaiting = snapshot.connectionState == ConnectionState.waiting;
    final MotionSessionRecord? record = _record;
    final List<String> measured = record == null
        ? const <String>[]
        : measuredSessionSummary(record);
    if (!isWaiting && generated == null && measured.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.section),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SectionHeading(
            title: isWaiting || generated != null
                ? 'AI summary'
                : 'Session summary',
          ),
          const SizedBox(height: AppSpace.heading),
          if (isWaiting)
            Text('Preparing a summary…', style: text.bodyMedium)
          else ...<Widget>[
            for (final (int index, String line)
                in (generated == null ? measured : <String>[generated]).indexed)
              Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : AppSpace.s2),
                child: ScoreText(line, style: text.bodyLarge),
              ),
            const SizedBox(height: AppSpace.s2),
            Text(
              generated == null
                  ? "An AI summary isn't available for this session. This "
                        'one lists your measurements and was not written by '
                        'AI.'
                  : 'Generated by AI from the scores and repetition counts of '
                        'this session. '
                        '${generated.contains(RegExp(r'exercise \d')) ? 'Exercises are '
                                  'numbered in the order you did them. ' : ''}'
                        'AI can make mistakes. This is not medical advice.',
              style: text.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// How many exercises [measuredSessionSummary] describes, so that a long
/// routine still has a short summary.
const int _maximumDescribed = 3;

/// Sentences built from the measurements alone. They name what the results
/// page shows only after opening an exercise: the measure that matched the
/// reference most closely, and the one that matched it least. Only an exercise
/// with a match score has such measures.
List<String> measuredSessionSummary(MotionSessionRecord record) {
  int total(int Function(MotionSessionStep step) count) => record.steps
      .fold<int>(0, (int sum, MotionSessionStep step) => sum + count(step));
  final int completed = total((step) => step.completedRepetitions);
  final int planned = total((step) => step.targetRepetitions);
  // An earlier version did not store every planned exercise.
  final bool isShort = completed < planned && record.plannedSteps != null;
  final List<String> outOfView = <String>[
    for (final MotionSessionStep step in record.steps)
      if (!step.assessed &&
          step.reasonCodes.contains(reasonLowCoverage) &&
          record.statusOf(step) != MotionStepStatus.skipped &&
          record.statusOf(step) != MotionStepStatus.notStarted)
        ?_exerciseName(step),
  ];
  return <String>[
    if (isShort)
      'You completed $completed of $planned planned '
          '${planned == 1 ? 'repetition' : 'repetitions'}.'
    else if (completed > 0)
      'You completed $completed '
          '${completed == 1 ? 'repetition' : 'repetitions'}.',
    for (final MotionSessionStep step
        in record.steps
            .where((step) => step.overallScore != null)
            .take(_maximumDescribed))
      ?_closestAndLeastClose(step),
    if (outOfView.isNotEmpty)
      "The camera couldn't see you well enough to measure "
          '${outOfView.length == 1 ? 'this exercise' : 'these exercises'}: '
          '${outOfView.join(', ')}.',
  ];
}

/// The name of the exercise, or null when a newer app version stored one that
/// this version does not know.
String? _exerciseName(MotionSessionStep step) {
  try {
    return motionExerciseById(step.exerciseId).shortTitle;
  } on ArgumentError {
    return null;
  }
}

String? _closestAndLeastClose(MotionSessionStep step) {
  final List<(String, int)> scores =
      <(String, double?)>[
            ('Range of motion', step.rangeScore),
            ('Pace', step.tempoScore),
            ('Smoothness', step.smoothnessScore),
            ('Left and right symmetry', step.symmetryScore),
          ]
          .where(((String, double?) score) => score.$2 != null)
          .map(((String, double?) score) => (score.$1, score.$2!.round()))
          .toList()
        ..sort(((String, int) a, (String, int) b) => b.$2.compareTo(a.$2));
  if (scores.length < 2) return null;
  final (String best, int high) = scores.first;
  final (String least, int low) = scores.last;
  final String? name = _exerciseName(step);
  if (name == null) return null;
  // A tie leaves nothing to single out.
  if (high == scores[1].$2 || low == scores[scores.length - 2].$2) return null;
  return '$name: $best matched the reference movement most closely '
      '($high/100). $least matched it least closely ($low/100).';
}
