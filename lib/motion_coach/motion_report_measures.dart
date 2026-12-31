import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_theme.dart';
import 'motion_exercise_catalog.dart';
import 'motion_score.dart' show ScoreText;

/// One value of a measurement. The label is null when the title of the
/// measurement already names it.
typedef MeasuredValue = ({String? label, String value});

/// One measurement: its name, its values, and what they mean.
@immutable
class MotionMeasure {
  const MotionMeasure(
    this.title, {
    this.values = const <MeasuredValue>[],
    this.text = '',
  });

  final String title;
  final List<MeasuredValue> values;

  /// Empty when the values say everything.
  final String text;

  bool get isEmpty => values.isEmpty && text.isEmpty;
}

/// Whether [exerciseId] moves both sides together.
bool usesBothSides(String exerciseId) =>
    findMotionExercise(exerciseId)?.engineSpec.laterality ==
    ExerciseLaterality.bilateralSync;

/// The measurements of a report, sorted by the figure that shows them.
///
/// The values come from the evidence behind the sentences. A sentence whose
/// numbers all stand beside it as values is left out. Reports of every version
/// stored their evidence in the same way, so earlier ones read the same.
class ReportFindings {
  ReportFindings(this.report)
    : focus = report.suggestion,
      _all = <String, num>{
        for (final ReportSection section in report.sections)
          ...section.evidence,
        for (final ReportFocus focus in report.focusPoints) ...focus.evidence,
      };

  final SessionReport report;

  /// The one suggestion of the page, or null when the measurements led to none.
  final ReportFocus? focus;
  final Map<String, num> _all;

  /// What the page shows as a figure, so the text beside it names only the rest.
  static const Set<String> _drawn = <String>{
    'range',
    'smaller',
    'pace',
    'sides',
  };

  /// Null for an exercise that only a newer version of the app knows.
  late final ExerciseWording? _wording =
      findMotionExercise(report.exerciseId) == null
      ? null
      : wordingFor(report.exerciseId);

  /// The typical range as a share of the demonstration.
  int? get rangePercent => _all['range_percent']?.round();

  /// The seconds for one repetition, of the person and of the demonstration.
  ({num you, num demonstration})? get pace =>
      switch ((_all['repetition_s'], _all['reference_s'])) {
        (final num you, final num demonstration) when demonstration > 0 => (
          you: you,
          demonstration: demonstration,
        ),
        _ => null,
      };

  /// The angle that each side moved through.
  ({num left, num right})? get sides =>
      switch ((_all['left_deg'], _all['right_deg'])) {
        (final num left, final num right) => (left: left, right: right),
        _ => null,
      };

  /// How range and pace compare with the demonstration, in one sentence. Null
  /// without a measurement, and for an exercise that this version does not know.
  late final String? result = _wording == null
      ? null
      : switch ((rangePercent, pace)) {
          (final int percent, (:final num you, :final num demonstration)) =>
            resultSentence(
              report.exerciseId,
              percent: percent,
              seconds: you,
              guideSeconds: demonstration,
            ),
          (final int percent, null) => rangeSentence(
            report.exerciseId,
            percent: percent,
          ),
          (null, (:final num you, :final num demonstration)) => paceSentence(
            seconds: you,
            guideSeconds: demonstration,
          ),
          (null, null) => null,
        };

  /// How the left side compared with the right one, or null when the report says
  /// nothing about them.
  late final String? sidesText = () {
    if (sides case (:final num left, :final num right) when _wording != null) {
      return sidesSentence(report.exerciseId, leftDeg: left, rightDeg: right);
    }
    for (final ReportSection section in report.sections) {
      if (section.kind == ReportSectionKind.sides) return section.text;
    }
    // One side did every repetition, and the camera did not see the other.
    final ReportRepetition? first = report.repetitions.firstOrNull;
    return first != null &&
            usesBothSides(report.exerciseId) &&
            first.side != 'both' &&
            report.repetitions.every((rep) => rep.side == first.side)
        ? first.note
        : null;
  }();

  /// The time for each part of a repetition.
  late final List<MeasuredValue> phases = _measure(
    '',
    '',
    _all,
    onlyPhases: true,
  ).values;

  /// What was seen before the advice of [focus], where no figure shows it. The
  /// advice stands above the figures, so its numbers stay in the sentence.
  late final String observation = switch (focus) {
    final ReportFocus focus when !_drawn.contains(focus.code) =>
      focus.observation,
    _ => '',
  };

  /// What was measured besides the figures of the page, such as smoothness and
  /// posture.
  late final List<MotionMeasure> others = <MotionMeasure>[
    for (final ReportFocus focus in report.otherSuggestions)
      _measure(
        focus.title,
        _drawn.contains(focus.code) ? focus.tip : focus.suggestion,
        focus.evidence,
        withPhases: false,
      ),
    for (final ReportSection section in report.sections)
      if (section.kind != ReportSectionKind.range &&
          section.kind != ReportSectionKind.timing &&
          section.kind != ReportSectionKind.sides &&
          section.kind != ReportSectionKind.limits)
        _measure(
          section.title,
          section.text,
          section.evidence,
          withPhases: false,
        ),
  ].where((MotionMeasure measure) => !measure.isEmpty).toList();

  MotionMeasure _measure(
    String title,
    String text,
    Map<String, num> evidence, {
    bool onlyPhases = false,
    bool withPhases = true,
  }) {
    final Set<String> stated = <String>{};
    num? read(String key) {
      final num? value = evidence[key];
      if (value != null) stated.add('$value');
      return value;
    }

    final num? out = read('out_s');
    final num? back = read('back_s');
    final num? hold = read('hold_s');
    final List<MeasuredValue> values = <MeasuredValue>[
      if (withPhases && out != null)
        (label: _wording?.outwardLabel ?? 'Going out', value: _seconds(out)),
      if (withPhases && back != null)
        (label: _wording?.backLabel ?? 'Coming back', value: _seconds(back)),
      if (withPhases && hold != null)
        (label: 'Hold at the peak', value: _seconds(hold)),
      if (!onlyPhases) ...<MeasuredValue>[
        if ((read('first_percent'), read('last_percent'), read('group_size'))
            case (
              final num first,
              final num last,
              final num size,
            )) ...<MeasuredValue>[
          (
            label: _group('First', size),
            value: '$first% of the demonstrated range',
          ),
          (
            label: _group('Last', size),
            value: '$last% of the demonstrated range',
          ),
        ],
      ],
    ];
    return MotionMeasure(
      title,
      values: values,
      text: text
          .split(_sentenceEnd)
          .where(
            (String line) =>
                line.isNotEmpty &&
                !(_number.hasMatch(line) &&
                    _number
                        .allMatches(line)
                        .every((Match n) => stated.contains(n[0]))),
          )
          .join(' '),
    );
  }

  static final RegExp _sentenceEnd = RegExp(r'(?<=\.)\s+');
  static final RegExp _number = RegExp(r'\d+(?:\.\d+)?');

  static String _seconds(num value) => '$value seconds';

  static String _group(String which, num size) =>
      size == 1 ? '$which repetition' : '$which $size repetitions';
}

/// Measurements below each other, each with its values at the right edge and
/// one sentence.
class MotionMeasures extends StatelessWidget {
  const MotionMeasures(this.measures, {super.key});

  final List<MotionMeasure> measures;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final (int index, MotionMeasure measure)
          in measures.indexed) ...<Widget>[
        if (index > 0) const SizedBox(height: AppSpace.s6),
        MotionMeasureView(measure),
      ],
    ],
  );
}

class MotionMeasureView extends StatelessWidget {
  const MotionMeasureView(this.measure, {super.key, this.showTitle = true});

  final MotionMeasure measure;

  /// False under a heading that says the same.
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final MeasuredValue? only = switch (measure.values) {
      [final MeasuredValue value] when value.label == null => value,
      _ => null,
    };
    final Widget title = Semantics(
      header: only == null,
      child: Text(measure.title, style: theme.titleMedium),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (only != null)
          MeasuredValueRow(label: title, value: only.value)
        else ...<Widget>[
          if (showTitle) title,
          for (final MeasuredValue value in measure.values)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.s1),
              child: MeasuredValueRow(
                label: Text(value.label!, style: theme.bodyLarge),
                value: value.value,
              ),
            ),
        ],
        if (measure.text.isNotEmpty) ...<Widget>[
          if (only != null || showTitle || measure.values.isNotEmpty)
            const SizedBox(height: AppSpace.s1),
          Text(measure.text, style: theme.bodyLarge),
        ],
      ],
    );
  }
}

/// A label with its value, read as one.
class MeasuredValueRow extends StatelessWidget {
  const MeasuredValueRow({super.key, required this.label, required this.value});

  final Widget label;
  final String value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    // The value goes below the label where both do not fit in one line.
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: AppSpace.s3,
      children: <Widget>[
        label,
        ScoreText(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}
