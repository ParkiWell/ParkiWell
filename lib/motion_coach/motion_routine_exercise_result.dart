import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_feedback_copy.dart';
import 'motion_reference_library.dart';
import 'motion_session_history.dart';
import 'motion_session_stage.dart' show guideSource;

/// How often the coach gave each kind of guidance, most frequent first.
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

/// One exercise of a routine: the count and score, and the measurements
/// behind them after a tap.
class MotionRoutineExerciseResult extends StatefulWidget {
  const MotionRoutineExerciseResult({
    super.key,
    required this.step,
    this.library,
    this.startsOpen = false,
  });

  final MotionSessionStep step;
  final MotionReferenceLibrary? library;
  final bool startsOpen;

  @override
  State<MotionRoutineExerciseResult> createState() =>
      _MotionRoutineExerciseResultState();
}

class _MotionRoutineExerciseResultState
    extends State<MotionRoutineExerciseResult> {
  late bool _open = widget.startsOpen && widget.step.assessed;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final MotionSessionStep step = widget.step;
    final double? score = step.overallScore;
    final bool still = MediaQuery.disableAnimationsOf(context);
    final Widget measurements = _open
        ? _Measurements(step: step, library: widget.library)
        : const SizedBox.shrink();
    // Large text leaves no room for the score beside the name.
    final bool stacked = MediaQuery.textScalerOf(context).scale(10) > 15;
    final Widget? number = score == null
        ? null
        : Semantics(
            label: '${score.round()} out of 100',
            excludeSemantics: true,
            child: Text('${score.round()}', style: text.headlineMedium),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          button: step.assessed,
          expanded: step.assessed ? _open : null,
          child: InkWell(
            onTap: step.assessed ? () => setState(() => _open = !_open) : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 20, 18),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(_title(step.exerciseId), style: text.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          '${step.completedRepetitions} of '
                          '${step.targetRepetitions} movements',
                          style: text.bodyMedium,
                        ),
                        if (number != null && stacked) number,
                        if (!step.assessed) ..._reasons(context),
                      ],
                    ),
                  ),
                  if (number != null && !stacked) ...<Widget>[
                    const SizedBox(width: 12),
                    number,
                  ],
                  if (step.assessed) ...<Widget>[
                    const SizedBox(width: 12),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: Duration(milliseconds: still ? 0 : 200),
                      child: Icon(
                        AppIcons.down,
                        size: 20,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        // An AnimatedSize with no duration fails during layout.
        if (still)
          measurements
        else
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: measurements,
          ),
      ],
    );
  }

  /// Why this exercise has no result, in fixed wording.
  List<Widget> _reasons(BuildContext context) => <Widget>[
    for (final String code in widget.step.reasonCodes)
      if (reasonCodeLabel(code) case final String reason)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(reason, style: Theme.of(context).textTheme.bodyMedium),
        ),
  ];

  static String _title(String exerciseId) {
    try {
      return motionExerciseById(exerciseId).shortTitle;
    } on ArgumentError {
      // A history entry written by a newer build may name an exercise this
      // one does not ship; the id is still better than an empty row.
      return exerciseId;
    }
  }
}

/// The measurements behind one score, movement by movement.
class _Measurements extends StatelessWidget {
  const _Measurements({required this.step, required this.library});

  final MotionSessionStep step;
  final MotionReferenceLibrary? library;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final MapEntry<String, int>? top = guidanceCounts(<MotionSessionStep>[
      step,
    ]).firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _ComponentBar(label: 'Movement size', value: step.rangeScore),
          _ComponentBar(label: 'Pace', value: step.tempoScore),
          _ComponentBar(label: 'Smoothness', value: step.smoothnessScore),
          _ComponentBar(label: 'Evenness', value: step.symmetryScore),
          // Repeated guidance is evidence about the session. Its kind and
          // its count both come from the engine.
          if (top != null && top.value > 1)
            Text(
              'The coach asked you to ${top.key} '
              '${top.value == 2 ? 'twice' : '${top.value} times'}.',
              style: text.bodyMedium,
            ),
          if (step.repetitions.isNotEmpty) ...<Widget>[
            const SizedBox(height: 14),
            Text('Movement by movement', style: text.titleSmall),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final MotionSessionRep rep in step.repetitions)
                  MotionEvidenceChip(label: _repetition(rep)),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Each one shows its size as a percentage of the guide.',
              style: text.bodyMedium,
            ),
            for (final String statement in step.evidenceStatements)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(statement, style: text.bodyMedium),
              ),
          ],
          _GuideSource(exerciseId: step.exerciseId, library: library),
        ],
      ),
    );
  }

  static String _repetition(MotionSessionRep rep) {
    final String side = switch (rep.side) {
      'left' => ' left',
      'right' => ' right',
      _ => '',
    };
    return '${rep.index}$side: ${rep.romPctOfReference.round()}%';
  }
}

/// Says whether the guide was measured from a person or modeled.
class _GuideSource extends StatefulWidget {
  const _GuideSource({required this.exerciseId, required this.library});

  final String exerciseId;
  final MotionReferenceLibrary? library;

  @override
  State<_GuideSource> createState() => _GuideSourceState();
}

class _GuideSourceState extends State<_GuideSource> {
  late final Future<String?> _source = _read();

  Future<String?> _read() async {
    final MotionReferenceLibrary library =
        widget.library ?? MotionReferenceLibrary.shared;
    try {
      final MotionExerciseDefinition exercise = motionExerciseById(
        widget.exerciseId,
      );
      await library.templateFor(exercise.exerciseId);
      return guideSource(library, exercise);
    } on Object catch (error, stackTrace) {
      AppLogger().warning(
        'Guide source for ${widget.exerciseId} is unknown',
        error,
        stackTrace,
      );
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _source,
    builder: (BuildContext context, AsyncSnapshot<String?> source) =>
        switch (source.data) {
          null => const SizedBox.shrink(),
          final String text => Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
        },
  );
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
        label: '$label, ${value.round()} out of 100',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(child: Text(label, style: text.bodyMedium)),
                const SizedBox(width: 10),
                Text('${value.round()}', style: text.titleSmall),
              ],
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
