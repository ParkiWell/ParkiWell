import 'dart:async';

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart'
    show comfortSentence, focusTexts, usualRangeShare;

import '../services/cloud_backend_service.dart';
import '../theme/app_theme.dart';
import '../utils/words.dart';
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
import 'motion_report_page.dart' show MotionFacts;
import 'motion_routine_exercise_result.dart';
import 'motion_routine_save.dart';
import 'motion_score.dart';
import 'motion_session_history.dart';

/// The results of a routine: what the person did, each planned exercise, how it
/// went, and one optional suggestion. The match score is in a closed row under
/// "Details".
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
    this.isEarlier = false,
    this.history,
  });

  /// Name of the routine. A full routine description is deliberately not
  /// required, because history entries may outlive the catalog.
  final String title;
  final MotionSessionRecord record;

  /// False when the session finished but could not be written to history.
  final bool saved;

  /// Whether the session was opened from the history, where nobody asks whether
  /// it was saved.
  final bool isEarlier;

  final MotionSessionHistory? history;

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
          return rangeChangeText(
            change,
            exercise: exercisePlural(step.exerciseId),
          );
        }
      }
    }
    return null;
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
            .map((cue) => 'If it feels comfortable, try to ${cue.key}.')
            .firstOrNull;
    final String? compared = _comparedWithEarlier;
    final List<(String, String)> more = <(String, String)>[
      if (suggestions.skip(1).join(' ') case final String lines
          when lines.isNotEmpty)
        ('Also for next time', lines),
      if (cues.isNotEmpty)
        (
          'Suggestions during the session',
          <String>[
            for (final MapEntry<String, int> cue in cues)
              '${sentence(cue.key)} ${switch (cue.value) {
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
              child: _Done(
                title: widget.title,
                record: record,
                isSaved: _saved && !widget.isEarlier,
              ),
            ),
            if (!_saved && record.completedRepetitions > 0) ...<Widget>[
              const SizedBox(height: AppSpace.s6),
              StatusCard(
                title: 'Results not saved',
                lines: const <String>[
                  "These results couldn't be saved on this device. You'll lose "
                      'them when you leave this page.',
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
                    ),
                ],
              ),
            ],
            if (compared != null || record.strengths.isNotEmpty) ...<Widget>[
              gap,
              const SectionHeading(title: 'How it went'),
              const SizedBox(height: AppSpace.heading),
              if (compared != null) Text(compared, style: text.bodyLarge),
              if (record.strengths.isNotEmpty) ...<Widget>[
                if (compared != null) const SizedBox(height: AppSpace.s3),
                Text(record.strengths.join(' '), style: text.bodyLarge),
              ],
            ],
            if (next != null) ...<Widget>[
              gap,
              const SectionHeading(title: 'For next time'),
              const SizedBox(height: AppSpace.heading),
              Text(next, style: text.bodyLarge),
            ],
            if (_saved &&
                record.overallScore != null &&
                MotionCoachPreferences.shared.aiSummaryEnabled &&
                MotionCoachPreferences.shared.syncResultsEnabled &&
                CloudBackendService().hasFullAccount)
              MotionAiSummaryCard(sessionId: record.id),
            if (record.isMeasured) ...<Widget>[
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
                    'Match score',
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
                  "If you're signed in and result backup is on, your results "
                      'are also backed up to your account.',
                if (record.completedRepetitions > 0)
                  'These results are not a diagnosis.',
                comfortSentence,
              ].join(' '),
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// What the person completed. It opens with what was done, and the list below it
/// says how each exercise ended.
class _Done extends StatelessWidget {
  const _Done({
    required this.title,
    required this.record,
    required this.isSaved,
  });

  final String title;
  final MotionSessionRecord record;

  /// Whether to say that the results are on this device now.
  final bool isSaved;

  int get _count => record.completedRepetitions;
  int get _completed => record.steps
      .where((step) => record.statusOf(step) == MotionStepStatus.completed)
      .length;
  bool get _isComplete =>
      !record.isSingleExercise &&
      _count > 0 &&
      _completed == record.plannedSteps;

  String get _heading => _isComplete
      ? 'Routine completed'
      : _count > 0
      ? repetitionsCompleted(_count)
      : record.isSingleExercise
      ? 'Exercise ended'
      : 'Routine ended';

  /// The rest in one or two sentences, or an empty text.
  String get _summary {
    if (_count == 0) {
      return "Motion Coach didn't count any repetitions, so this session "
          "wasn't saved.";
    }
    final int? planned = record.plannedSteps;
    // An exercise that was skipped halfway also ended early, but the person went
    // on after it.
    final MotionSessionStep? last = record.isSingleExercise
        ? null
        : record.steps
              .where(
                (step) => record.statusOf(step) != MotionStepStatus.notStarted,
              )
              .lastOrNull;
    return <String>[
      if (_isComplete)
        '${counted(_completed, 'exercise')}, ${counted(_count, 'repetition')}.'
      else if (!record.isSingleExercise && _completed > 0)
        planned == null
            ? '${counted(_completed, 'exercise')} completed.'
            : '$_completed of ${counted(planned, 'exercise')} fully completed.',
      if (last != null && record.statusOf(last) == MotionStepStatus.endedEarly)
        'You stopped during ${exercisePlural(last.exerciseId)}.',
      if (isSaved) 'Your results are saved on this device.',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          header: true,
          child: WholeWordText(_heading, style: text.headlineLarge),
        ),
        const SizedBox(height: AppSpace.s1),
        WholeWordText(title, style: text.titleLarge),
        const SizedBox(height: AppSpace.s1),
        Text(
          sessionTimeLabel(context, record.completedAt),
          style: text.bodyMedium,
        ),
        if (_summary case final String summary
            when summary.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpace.s4),
          Text(summary, style: text.bodyLarge),
        ],
      ],
    );
  }
}
