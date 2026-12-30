import 'dart:async';

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart'
    show focusTexts, strengthTexts, usualRangeShare, wordingFor;

import '../services/cloud_backend_service.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/status_card.dart';
import 'motion_ai_summary_card.dart';
import 'motion_coach_layout.dart';
import 'motion_coach_preferences.dart';
import 'motion_disclosure.dart';
import 'motion_exercise_catalog.dart';
import 'motion_feedback_copy.dart';
import 'motion_reference_library.dart';
import 'motion_report_page.dart' show MotionFacts;
import 'motion_routine_exercise_result.dart';
import 'motion_routine_save.dart';
import 'motion_score.dart';
import 'motion_session_history.dart';

/// The results of a routine: how many of its exercises were done, one
/// observation, one optional suggestion, and each planned exercise. The match
/// score is in a closed row under "Details".
///
/// It also shows a single exercise that was counted and could not be measured.
///
/// Every number is an engine measurement and every sentence is one that the
/// engine or the app's fixed wording provides.
class MotionRoutineResultsScreen extends StatefulWidget {
  /// Takes an already-parsed record on purpose: parsing the raw evaluation
  /// here would repeat, unguarded, exactly the parse the caller just
  /// protected with a try/catch, and crash the results route on the one
  /// input that protection exists for.
  const MotionRoutineResultsScreen({
    super.key,
    required this.title,
    required this.record,
    this.saved = true,
    this.history,
    this.library,
  });

  /// Name of the routine. A full routine description is deliberately not
  /// required, because history entries may outlive the catalog.
  final String title;
  final MotionSessionRecord record;

  /// False when the session finished but could not be written to history.
  final bool saved;

  final MotionSessionHistory? history;
  final MotionReferenceLibrary? library;

  @override
  State<MotionRoutineResultsScreen> createState() =>
      _MotionRoutineResultsScreenState();
}

class _MotionRoutineResultsScreenState
    extends State<MotionRoutineResultsScreen> {
  late bool _saved = widget.saved;

  MotionSessionRecord get _record => widget.record;
  MotionSessionHistory get _history =>
      widget.history ?? MotionSessionHistory.shared;

  Future<void> _saveAgain() async {
    final bool saved = await saveMotionRoutine(
      _record,
      const <String, Object?>{},
      history: _history,
    );
    if (!mounted) return;
    setState(() => _saved = saved);
    showAppMessage(
      context,
      saved ? 'Results saved' : "Couldn't save the results. Try again.",
    );
  }

  /// How the range in one exercise compares with earlier sessions, the most
  /// noticeable change first.
  String? get _comparedWithEarlier {
    for (final RangeChange wanted in const <RangeChange>[
      RangeChange.larger,
      RangeChange.smaller,
      RangeChange.similar,
    ]) {
      for (final MotionSessionStep step in _record.steps) {
        if (_history.rangeComparedWithEarlier(_record, step)
            case final RangeComparison change when change.change == wanted) {
          return rangeChangeText(change, exercise: _plural(step.exerciseId));
        }
      }
    }
    return null;
  }

  static String _plural(String exerciseId) {
    try {
      return wordingFor(exerciseId).plural;
    } on Object {
      // A newer version of the app can have stored another exercise.
      return 'this exercise';
    }
  }

  /// Whether every exercise came close to the range that the person usually
  /// reaches in it. More range is not suggested then.
  bool get _isUsualRange {
    bool known = false;
    for (final MotionSessionStep step in _record.steps) {
      final double? range = step.medianRomDeg;
      if (range == null) continue;
      final double? usual = _history.usualRangeBefore(_record, step.exerciseId);
      if (usual == null || range < usualRangeShare * usual) return false;
      known = true;
    }
    return known;
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final MotionSessionRecord record = _record;
    const Widget gap = SizedBox(height: AppSpace.section);
    final bool usual = _isUsualRange;
    final List<MapEntry<String, int>> cues = guidanceCounts(record.steps);
    final List<String> suggestions = <String>[
      for (final String line in record.suggestions)
        if (!usual || line != focusTexts['range']) line,
    ];
    final String? next =
        suggestions.firstOrNull ??
        cues
            .where((cue) => !usual || cue.key != cueLabel('amplitude'))
            .map((cue) => 'If comfortable, try to ${cue.key}.')
            .firstOrNull;
    final String? compared = _comparedWithEarlier;
    final String? observation = compared ?? record.strengths.firstOrNull;
    final List<(String, String)> more = <(String, String)>[
      if (record.strengths.where((line) => line != observation).join(' ')
          case final String lines when lines.isNotEmpty)
        ('Close to the reference movement', lines),
      if (suggestions.skip(1).join(' ') case final String lines
          when lines.isNotEmpty)
        ('Also for next time', lines),
      if (cues.isNotEmpty)
        (
          'Suggestions during the session',
          <String>[
            for (final MapEntry<String, int> cue in cues)
              '${_capitalized(cue.key)} ${switch (cue.value) {
                1 => '(suggested once)',
                2 => '(suggested twice)',
                final int times => '(suggested $times times)',
              }}',
          ].join('\n'),
        ),
    ];
    return AppPage(
      title: record.isSingleExercise ? 'Session results' : 'Routine results',
      dock: ModernButton(
        text: 'Done',
        onPressed: () => Navigator.of(context).pop(),
      ),
      body: MotionScreenScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Reveal(
              child: _Done(title: widget.title, record: record),
            ),
            if (!_saved && record.completedRepetitions == 0) ...<Widget>[
              const SizedBox(height: AppSpace.s4),
              Text(
                'This session was not saved because no repetitions were '
                'counted.',
                style: text.bodyLarge,
              ),
            ] else if (!_saved) ...<Widget>[
              const SizedBox(height: AppSpace.s6),
              StatusCard(
                title: 'Results not saved',
                lines: const <String>[
                  "These results couldn't be saved on this device. They will "
                      'be lost when you leave this page.',
                ],
                tone: StatusTone.attention,
                isLive: true,
                actions: <Widget>[
                  ModernButton(
                    text: 'Try saving again',
                    isOutlined: true,
                    onPressed: () => unawaited(_saveAgain()),
                  ),
                ],
              ),
            ],
            if (observation != null) ...<Widget>[
              gap,
              SectionHeading(
                title: compared == null
                    ? _measureOf(observation)
                    : 'Compared with your earlier sessions',
              ),
              const SizedBox(height: AppSpace.heading),
              Text(observation, style: text.bodyLarge),
            ],
            if (next != null) ...<Widget>[
              gap,
              const SectionHeading(title: 'Suggested focus'),
              const SizedBox(height: AppSpace.heading),
              Text(next, style: text.bodyLarge),
            ],
            if (record.steps.isNotEmpty) ...<Widget>[
              gap,
              SectionHeading(
                title: record.steps.length == 1 ? 'Exercise' : 'Exercises',
              ),
              const SizedBox(height: AppSpace.heading),
              GroupedSection(
                children: <Widget>[
                  for (final MotionSessionStep step in record.steps)
                    MotionRoutineExerciseResult(
                      step: step,
                      status: record.statusOf(step),
                      library: widget.library,
                    ),
                ],
              ),
            ],
            if (_saved &&
                record.overallScore != null &&
                MotionCoachPreferences.shared.aiSummaryEnabled &&
                MotionCoachPreferences.shared.syncResultsEnabled &&
                CloudBackendService().hasFullAccount)
              MotionAiSummaryCard(sessionId: record.id),
            if (record.assessedSteps > 0) ...<Widget>[
              gap,
              const SectionHeading(title: 'Details'),
              const SizedBox(height: AppSpace.heading),
              GroupedSection(
                children: <Widget>[
                  if (more.isNotEmpty)
                    MotionDisclosure.titled(
                      'More about this session',
                      child: MotionFacts(more),
                    ),
                  MotionDisclosure.titled(
                    'Movement match score',
                    child: MotionScoreDetails(
                      score: record.overallScore,
                      hasMeasuredReference: record.steps.any(
                        (step) => hasMeasuredReference(step.exerciseId),
                      ),
                      previous: _history.resultBefore(record),
                      isRoutine: !record.isSingleExercise,
                    ),
                  ),
                ],
              ),
            ],
            gap,
            Text(
              <String>[
                if (_saved)
                  'Saved on this device. If you are signed in and result '
                      'backup is on, your results are also backed up to your '
                      'account.',
                'These results are not a diagnosis. Move within a comfortable '
                    'range, and stop if you feel pain, dizziness, or '
                    'shortness of breath.',
              ].join(' '),
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// Names the measure behind [strength] as the report of one exercise does. An
/// earlier version of the app can have stored another sentence.
String _measureOf(String strength) => switch (strength) {
  _ when strength == strengthTexts['range'] => 'Range of motion',
  _ when strength == strengthTexts['tempo'] => 'Pace',
  _ when strength == strengthTexts['smoothness'] => 'Smoothness',
  _ when strength == strengthTexts['symmetry'] => 'Left and right sides',
  _ => 'In this session',
};

String _capitalized(String text) =>
    '${text[0].toUpperCase()}${text.substring(1)}';

/// What the person completed.
class _Done extends StatelessWidget {
  const _Done({required this.title, required this.record});

  final String title;
  final MotionSessionRecord record;

  /// "2 of 5 exercises done", or without the total for a routine that an
  /// earlier version ended early.
  String get _exercises {
    final int done = record.steps
        .where((step) => record.statusOf(step) == MotionStepStatus.completed)
        .length;
    final int? planned = record.plannedSteps;
    return planned == null
        ? '$done ${done == 1 ? 'exercise' : 'exercises'} done'
        : '$done of $planned ${planned == 1 ? 'exercise' : 'exercises'} done';
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final int count = record.completedRepetitions;
    final MotionSessionStep? only = record.isSingleExercise
        ? record.steps.firstOrNull
        : null;
    final MotionStepStatus? status = only == null
        ? null
        : record.statusOf(only);
    final String? early = only != null
        ? shortfallText(status)
        : record.endedEarly
        ? 'You ended the routine early.'
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          header: true,
          child: WholeWordText(title, style: text.headlineLarge),
        ),
        const SizedBox(height: AppSpace.s2),
        MetadataLine(<String>[
          if (only != null)
            repetitionsDone(only, status)
          else ...<String>[
            _exercises,
            count == 1 ? '1 repetition' : '$count repetitions',
          ],
        ], style: text.titleLarge),
        if (early != null) ...<Widget>[
          const SizedBox(height: AppSpace.s1),
          Text(early, style: text.bodyLarge),
        ],
        const SizedBox(height: AppSpace.s1),
        Text(
          sessionTimeLabel(context, record.completedAt),
          style: text.bodyMedium,
        ),
      ],
    );
  }
}
