import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_theme.dart';
import '../utils/words.dart';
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

/// Sorts the measurements of a report by the questions that they answer.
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

  static const Set<String> _rangeCodes = <String>{'range', 'smaller'};

  /// Null for an exercise that only a newer version of the app knows.
  late final ExerciseWording? _wording =
      findMotionExercise(report.exerciseId) == null
      ? null
      : wordingFor(report.exerciseId);

  /// Range of motion and the time for one repetition.
  late final List<MotionMeasure> main = <MotionMeasure>[
    if (_all['range_percent'] case final num percent)
      MotionMeasure(
        'Range of motion',
        // Words lead, because a camera does not measure to a percent. The exact
        // value is among the other measurements.
        values: <MeasuredValue>[if (_wording == null) _exactRange(percent)],
        text: <String>[
          if (_wording != null)
            rangeSentence(
              report.exerciseId,
              percent: percent.round(),
              repetitions: report.repetitions.length,
            ),
          // A suggestion for more range says it itself.
          if (percent < 90 && focus?.code != 'range')
            "You don't need to match the guide's full range.",
        ].join(' '),
      ),
    if ((_all['repetition_s'], _all['reference_s']) case (
      final num seconds,
      final num guideSeconds,
    ) when guideSeconds > 0)
      MotionMeasure(
        'Repetition duration',
        values: <MeasuredValue>[
          (label: 'You', value: _seconds(seconds)),
          (label: 'Guide', value: _seconds(guideSeconds)),
        ],
        text: paceSentence(seconds: seconds, guideSeconds: guideSeconds),
      ),
  ];

  /// What stood out besides range and pace: a difference with a suggestion, how
  /// the two sides compared, and otherwise what went well.
  late final List<MotionMeasure> noticed = () {
    final ReportFocus? focus = this.focus;
    final List<MotionMeasure> found = <MotionMeasure>[
      if (focus != null &&
          !_rangeCodes.contains(focus.code) &&
          focus.code != 'pace' &&
          focus.code != 'sides')
        focus.code == 'return_pace'
            ? _phases
            : _measure(focus.title, focus.observation, focus.evidence),
      ?_sides,
    ];
    for (final ReportSectionKind kind in const <ReportSectionKind>[
      ReportSectionKind.sequence,
      ReportSectionKind.steadiness,
      ReportSectionKind.form,
    ]) {
      for (final ReportSection section in report.sections) {
        if (section.kind == kind && found.length < 2) {
          found.add(_measure(section.title, section.text, section.evidence));
        }
      }
    }
    return found;
  }();

  /// How the left side compared with the right one, or null when the report says
  /// nothing about them.
  MotionMeasure? get _sides {
    const String title = 'Left and right sides';
    if ((_all['left_deg'], _all['right_deg']) case (
      final num left,
      final num right,
    ) when _wording != null) {
      return MotionMeasure(
        title,
        text: sidesSentence(report.exerciseId, leftDeg: left, rightDeg: right),
      );
    }
    for (final ReportSection section in report.sections) {
      if (section.kind == ReportSectionKind.sides) {
        return _measure(title, section.text, section.evidence);
      }
    }
    // One side did every repetition, and the camera did not see the other.
    final ReportRepetition? first = report.repetitions.firstOrNull;
    return first != null &&
            usesBothSides(report.exerciseId) &&
            first.side != 'both' &&
            report.repetitions.every((rep) => rep.side == first.side)
        ? MotionMeasure(title, text: first.note)
        : null;
  }

  /// The time for each part of a repetition.
  MotionMeasure get _phases =>
      _measure('Pace in each direction', '', _all, onlyPhases: true);

  /// Everything else that was measured.
  late final List<MotionMeasure> others = <MotionMeasure>[
    if (_all['range_percent'] case final num percent when _wording != null)
      MotionMeasure(
        'Range of motion',
        values: <MeasuredValue>[_exactRange(percent)],
      ),
    for (final ReportFocus focus in report.otherSuggestions)
      if (focus.code != 'return_pace')
        _measure(
          focus.title,
          // The page describes these above already.
          _rangeCodes.contains(focus.code) ||
                  focus.code == 'pace' ||
                  focus.code == 'sides'
              ? focus.tip
              : focus.suggestion,
          focus.evidence,
        ),
    if (focus?.code != 'return_pace') _phases,
    if ((_all['left_deg'], _all['right_deg']) case (
      final num left,
      final num right,
    ))
      MotionMeasure(
        'Angle of each side',
        values: <MeasuredValue>[
          (label: 'Left', value: '$left degrees'),
          (label: 'Right', value: '$right degrees'),
        ],
        text: 'The angle that each side moved through.',
      ),
    for (final ReportSection section in report.sections)
      if (section.kind != ReportSectionKind.range &&
          section.kind != ReportSectionKind.timing &&
          section.kind != ReportSectionKind.sides &&
          section.kind != ReportSectionKind.limits &&
          !noticed.any((MotionMeasure m) => m.title == section.title))
        _measure(section.title, section.text, section.evidence),
  ].where((MotionMeasure measure) => !measure.isEmpty).toList();

  static MeasuredValue _exactRange(num percent) =>
      (label: null, value: "${percent.round()}% of the guide's");

  MotionMeasure _measure(
    String title,
    String text,
    Map<String, num> evidence, {
    bool onlyPhases = false,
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
      if (out != null)
        (
          label: sentence(_wording?.outward ?? 'going out'),
          value: _seconds(out),
        ),
      if (back != null)
        (
          label: sentence(_wording?.back ?? 'coming back'),
          value: _seconds(back),
        ),
      if (hold != null) (label: 'Hold at the peak', value: _seconds(hold)),
      if (!onlyPhases) ...<MeasuredValue>[
        if ((read('first_percent'), read('last_percent'), read('group_size'))
            case (
              final num first,
              final num last,
              final num size,
            )) ...<MeasuredValue>[
          (label: _group('First', size), value: "$first% of the guide's"),
          (label: _group('Last', size), value: "$last% of the guide's"),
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
