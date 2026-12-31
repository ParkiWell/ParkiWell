import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show reasonNoCompleteReps;

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import 'motion_disclosure.dart';
import 'motion_exercise_catalog.dart';
import 'motion_feedback_copy.dart';
import 'motion_report_figures.dart';
import 'motion_report_measures.dart';
import 'motion_report_page.dart' show estimatedReference;
import 'motion_score.dart';
import 'motion_session_history.dart';

/// How often Motion Coach gave each kind of guidance, most frequent first.
/// Praise and the invitation to start are not guidance.
List<MapEntry<String, int>> guidanceCounts(Iterable<MotionSessionStep> steps) {
  final Map<String, int> counts = <String, int>{};
  for (final MotionSessionStep step in steps) {
    for (final MapEntry<String, int> cue in step.cueCounts.entries) {
      if (cue.key == 'positive' ||
          cue.key == 'ready_to_start' ||
          cue.value <= 0) {
        continue;
      }
      if (cueLabel(cue.key) case final String label) {
        counts.update(
          label,
          (int count) => count + cue.value,
          ifAbsent: () => cue.value,
        );
      }
    }
  }
  return counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
}

/// One planned exercise of a routine: how it ended and what was done, and the
/// measurements behind it after a tap.
class MotionRoutineExerciseResult extends StatelessWidget {
  const MotionRoutineExerciseResult({
    super.key,
    required this.step,
    required this.status,
  });

  final MotionSessionStep step;
  final MotionStepStatus? status;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final bool isDone = status == MotionStepStatus.completed;
    final bool isUnmeasured = !step.assessed && step.completedRepetitions > 0;
    final Widget header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(exerciseName(step.exerciseId), style: text.titleMedium),
        const SizedBox(height: 2),
        FactsLine(<Fact>[
          if (stepStatusLabel(status) case final String label)
            (isDone ? AppIcons.checkCircle : AppIcons.circle, label),
          if (step.completedRepetitions > 0 ||
              status != MotionStepStatus.skipped &&
                  status != MotionStepStatus.notStarted)
            (AppIcons.repetitions, repetitionsDone(step, status)),
          if (step.rangeInDegrees case (:final int you, demonstration: _))
            (AppIcons.range, 'Range $you°'),
          if (isUnmeasured) (AppIcons.info, 'Not measured'),
        ], color: isDone ? context.colors.movement : null),
        // The camera is not to blame for an exercise that nobody did.
        if (!step.assessed &&
            status != MotionStepStatus.skipped &&
            status != MotionStepStatus.notStarted)
          for (final String code in step.reasonCodes)
            // The count above already says that there were none.
            if (code != reasonNoCompleteReps)
              if (reasonCodeLabel(code) case final String reason)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.s1),
                  child: Text(reason, style: text.bodyMedium),
                ),
      ],
    );
    return step.assessed
        ? MotionDisclosure(
            header: header,
            child: _Measurements(step: step),
          )
        : Padding(
            padding: const EdgeInsets.all(AppSpace.card),
            child: SizedBox(
              width: double.infinity,
              child: MergeSemantics(child: header),
            ),
          );
  }
}

/// What was measured in one exercise, each repetition, and the parts of the
/// score.
class _Measurements extends StatelessWidget {
  const _Measurements({required this.step});

  final MotionSessionStep step;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    // The parts explain the score, so they need one.
    final double? score = step.overallScore;
    final ({int demonstration, int you})? range = step.rangeInDegrees;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (range != null) ...<Widget>[
          Text('Range of motion', style: text.titleSmall),
          const SizedBox(height: AppSpace.s2),
          MeasureBars(<MeasureBar>[
            MeasureBar(
              label: 'You',
              value: range.you.toDouble(),
              text: '${range.you}°',
            ),
            MeasureBar(
              label: 'Demonstration',
              value: range.demonstration.toDouble(),
              text: '${range.demonstration}°',
              isReference: true,
            ),
          ]),
          if (!hasMeasuredReference(step.exerciseId)) ...<Widget>[
            const SizedBox(height: AppSpace.s2),
            Text(estimatedReference, style: text.bodyMedium),
          ],
          if (step.repetitions.length >= 3) ...<Widget>[
            const SizedBox(height: AppSpace.s6),
            Text('Each repetition', style: text.titleSmall),
            const SizedBox(height: AppSpace.s2),
            MeasureColumns(
              reference: range.demonstration.toDouble(),
              onSelect: null,
              columns: <MeasureColumn>[
                for (final MotionSessionRep rep in step.repetitions)
                  _column(rep),
              ],
            ),
            const SizedBox(height: AppSpace.s2),
            DashedLineKey(degrees: range.demonstration),
          ],
          if (_others.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.s6),
            for (final (String label, String value) in _others)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.s2),
                child: MeasuredValueRow(
                  label: Text(label, style: text.bodyLarge),
                  value: value,
                ),
              ),
          ],
          if (step.completedRepetitions - step.repetitions.length
              case final int hidden && > 0) ...<Widget>[
            const SizedBox(height: AppSpace.s2),
            Text(
              uncomparedText(
                hidden: hidden,
                counted: step.completedRepetitions,
              ),
              style: text.bodyMedium,
            ),
          ],
        ],
        if (score != null) ...<Widget>[
          const SizedBox(height: AppSpace.s6),
          MotionMeasureView(
            MotionMeasure(
              'Match score',
              values: <MeasuredValue>[
                (label: null, value: '${score.round()}/100'),
              ],
              text: 'It combines these parts, each scored out of 100.',
            ),
          ),
          const SizedBox(height: AppSpace.s3),
          _ComponentBar(label: 'Range of motion', value: step.rangeScore),
          _ComponentBar(label: 'Pace', value: step.tempoScore),
          _ComponentBar(label: 'Smoothness', value: step.smoothnessScore),
          _ComponentBar(
            label: 'Left and right sides',
            value: step.symmetryScore,
          ),
        ],
      ],
    );
  }

  List<(String, String)> get _others => <(String, String)>[
    if (step.medianTempoSeconds case final double seconds)
      (
        step.repetitions.length == 1 ? 'Repetition' : 'Typical repetition',
        '${seconds.toStringAsFixed(1)} seconds',
      ),
    if (step.coverage case final double share)
      (
        'In clear view',
        share >= 0.98 ? 'Throughout' : '${(100 * share).round()}% of the time',
      ),
  ];

  static MeasureColumn _column(MotionSessionRep rep) {
    final String? side = switch (rep.side) {
      'left' => 'Left',
      'right' => 'Right',
      _ => null,
    };
    return MeasureColumn(
      name: '${rep.index}',
      detail: side,
      value: rep.romDeg,
      spoken: <String>[
        'Repetition ${rep.index}',
        if (side != null) '$side side',
        '${rep.romDeg.round()} degrees',
      ].join(', '),
    );
  }
}

class _ComponentBar extends StatelessWidget {
  const _ComponentBar({required this.label, required this.value});

  final String label;

  /// Null when the exercise does not measure this.
  final double? value;

  @override
  Widget build(BuildContext context) {
    final double? value = this.value;
    if (value == null) return const SizedBox.shrink();
    final colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Semantics(
        label: spokenScores('$label, ${value.round()}/100'),
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AdaptiveRow(
              stackedGap: 0,
              trailing: Text('${value.round()}/100', style: text.titleSmall),
              child: Text(label, style: text.bodyMedium),
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: (value / 100).clamp(0.0, 1.0),
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              backgroundColor: colors.surfaceVariant,
              color: colors.movement,
            ),
          ],
        ),
      ),
    );
  }
}
