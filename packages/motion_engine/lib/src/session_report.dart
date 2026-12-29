/// Writes a detailed session report from measured evidence.
///
/// The report is deterministic and built on the device. Every sentence is a
/// fixed template chosen by the measurements, and every number in a sentence
/// is taken from the evidence map stored next to it.
library;

import 'dart:math' as math;

import 'comparison.dart';
import 'confidence.dart';
import 'exercise_specs.dart';
import 'exercise_wording.dart';
import 'movement_form.dart';
import 'movement_pattern.dart';
import 'reference_motion.dart';
import 'scoring.dart';
import 'segmentation.dart';

enum ReportSectionKind {
  overview,
  strengths,
  range,
  timing,
  steadiness,
  sides,
  sequence,
  form,

  /// What the camera could not see or judge.
  limits,
}

final class ReportSection {
  const ReportSection({
    required this.kind,
    required this.title,
    required this.text,
    required this.evidence,
  });

  factory ReportSection.fromJson(Map<String, Object?> json) => ReportSection(
        kind: ReportSectionKind.values.byName(json['kind']! as String),
        title: json['title']! as String,
        text: json['text']! as String,
        evidence: _evidenceFromJson(json['evidence']),
      );

  final ReportSectionKind kind;
  final String title;
  final String text;

  /// Values behind the text, rounded exactly as they are written.
  final Map<String, num> evidence;

  Map<String, Object?> toJson() => <String, Object?>{
        'kind': kind.name,
        'title': title,
        'text': text,
        'evidence': evidence,
      };
}

/// One thing to work on, with one practical suggestion.
final class ReportFocus {
  const ReportFocus({
    required this.code,
    required this.title,
    required this.suggestion,
    required this.evidence,
  });

  factory ReportFocus.fromJson(Map<String, Object?> json) => ReportFocus(
        code: json['code']! as String,
        title: json['title']! as String,
        suggestion: json['suggestion']! as String,
        evidence: _evidenceFromJson(json['evidence']),
      );

  final String code;
  final String title;
  final String suggestion;
  final Map<String, num> evidence;

  Map<String, Object?> toJson() => <String, Object?>{
        'code': code,
        'title': title,
        'suggestion': suggestion,
        'evidence': evidence,
      };
}

final class ReportRepetition {
  const ReportRepetition({
    required this.index,
    required this.startMs,
    required this.peakMs,
    required this.endMs,
    required this.side,
    required this.rangeRatio,
    required this.leftDeg,
    required this.rightDeg,
    required this.durationS,
    required this.tempoRatio,
    required this.note,
    required this.isBest,
    required this.needsAttention,
  });

  factory ReportRepetition.fromJson(Map<String, Object?> json) =>
      ReportRepetition(
        index: json['index']! as int,
        startMs: json['start_ms']! as int,
        peakMs: json['peak_ms']! as int,
        endMs: json['end_ms']! as int,
        side: json['side']! as String,
        rangeRatio: (json['range_ratio']! as num).toDouble(),
        leftDeg: (json['left_deg'] as num?)?.toDouble(),
        rightDeg: (json['right_deg'] as num?)?.toDouble(),
        durationS: (json['duration_s']! as num).toDouble(),
        tempoRatio: (json['tempo_ratio']! as num).toDouble(),
        note: json['note']! as String,
        isBest: json['is_best']! as bool,
        needsAttention: json['needs_attention']! as bool,
      );

  final int index;

  /// Milliseconds from the first frame of the recording.
  final int startMs;
  final int peakMs;
  final int endMs;
  final String side;
  final double rangeRatio;
  final double? leftDeg;
  final double? rightDeg;
  final double durationS;
  final double tempoRatio;
  final String note;
  final bool isBest;

  /// The repetition with the most room to improve. No repetition is marked
  /// when all of them went well.
  final bool needsAttention;

  Map<String, Object?> toJson() => <String, Object?>{
        'index': index,
        'start_ms': startMs,
        'peak_ms': peakMs,
        'end_ms': endMs,
        'side': side,
        'range_ratio': rangeRatio,
        'left_deg': leftDeg,
        'right_deg': rightDeg,
        'duration_s': durationS,
        'tempo_ratio': tempoRatio,
        'note': note,
        'is_best': isBest,
        'needs_attention': needsAttention,
      };
}

final class SessionReport {
  const SessionReport({
    required this.exerciseId,
    required this.headline,
    required this.overview,
    required this.sections,
    required this.focusPoints,
    required this.repetitions,
    required this.confidence,
    required this.confidenceReason,
    required this.match,
    required this.likelyExerciseId,
    required this.provenance,
    required this.provenanceLabel,
    required this.score,
  });

  factory SessionReport.fromJson(Map<String, Object?> json) {
    List<Map<String, Object?>> list(String key) =>
        (json[key]! as List<Object?>).cast<Map<String, Object?>>();
    return SessionReport(
      exerciseId: json['exercise_id']! as String,
      headline: json['headline']! as String,
      overview: ReportSection.fromJson(
        json['overview']! as Map<String, Object?>,
      ),
      sections: list('sections').map(ReportSection.fromJson).toList(),
      focusPoints: list('focus_points').map(ReportFocus.fromJson).toList(),
      repetitions: list('repetitions').map(ReportRepetition.fromJson).toList(),
      confidence: ConfidenceLevel.values.byName(json['confidence']! as String),
      confidenceReason: json['confidence_reason']! as String,
      match: ExerciseMatch.values.byName(json['match']! as String),
      likelyExerciseId: json['likely_exercise_id'] as String?,
      provenance: ReferenceProvenance.values.byName(
        json['provenance']! as String,
      ),
      provenanceLabel: json['provenance_label']! as String,
      score: (json['score'] as num?)?.toDouble(),
    );
  }

  final String exerciseId;
  final String headline;
  final ReportSection overview;

  /// Sections in reading order. A section without evidence is left out.
  final List<ReportSection> sections;

  /// At most two, or one when the evidence is only partial.
  final List<ReportFocus> focusPoints;
  final List<ReportRepetition> repetitions;
  final ConfidenceLevel confidence;
  final String confidenceReason;
  final ExerciseMatch match;

  /// Exercise that the movement resembled when [match] is different.
  final String? likelyExerciseId;
  final ReferenceProvenance provenance;

  /// Short label for the source of the comparison.
  final String provenanceLabel;

  /// Mean repetition score from 0 to 100, or null when nothing was measured.
  final double? score;

  /// Whether the report describes measured repetitions.
  bool get hasMeasurements => repetitions.isNotEmpty;

  /// The report as continuous text, for reading aloud or sharing.
  String get plainText => <String>[
        headline,
        overview.text,
        for (final ReportSection section in sections)
          if (section.kind != ReportSectionKind.limits)
            '${section.title}. ${section.text}',
        for (final ReportFocus focus in focusPoints)
          '${focus.title}. ${focus.suggestion}',
        for (final ReportSection section in sections)
          if (section.kind == ReportSectionKind.limits)
            '${section.title}. ${section.text}',
      ].join('\n\n');

  Map<String, Object?> toJson() => <String, Object?>{
        'schema_version': 'session-report.v1',
        'exercise_id': exerciseId,
        'headline': headline,
        'overview': overview.toJson(),
        'sections': <Object?>[
          for (final ReportSection section in sections) section.toJson(),
        ],
        'focus_points': <Object?>[
          for (final ReportFocus focus in focusPoints) focus.toJson(),
        ],
        'repetitions': <Object?>[
          for (final ReportRepetition rep in repetitions) rep.toJson(),
        ],
        'confidence': confidence.name,
        'confidence_reason': confidenceReason,
        'match': match.name,
        'likely_exercise_id': likelyExerciseId,
        'provenance': provenance.name,
        'provenance_label': provenanceLabel,
        'score': score,
      };
}

Map<String, num> _evidenceFromJson(Object? json) =>
    (json! as Map<String, Object?>).map(
      (String key, Object? value) => MapEntry<String, num>(key, value! as num),
    );

/// Build the report for one analyzed session.
SessionReport buildSessionReport(MovementComparison comparison) =>
    comparison.isMeasurable
        ? _ReportBuilder(comparison).build()
        : _unmeasuredReport(comparison);

// Limits that decide which observations are worth a sentence. They sit well
// outside the variation of the reference footage.
const double _fullRange = 0.9;
const double _shortRange = 0.8;
const double _farPastRange = 1.5;
const double _quickTempo = 0.75;
const double _slowTempo = 1.5;
const double _unevenSides = 0.8;
const double _evenSides = 0.88;
const double _declining = 0.88;
const double _growing = 1.1;
const double _steady = 0.15;
const double _unsteady = 0.25;

/// Collects text and the values it mentions.
final class _Prose {
  final StringBuffer _text = StringBuffer();
  final Map<String, num> evidence = <String, num>{};

  void add(String sentence) {
    if (_text.isNotEmpty) {
      _text.write(' ');
    }
    _text.write(sentence);
  }

  /// Record [value] as evidence and return it as it should be written.
  String number(String key, num value, {int digits = 0}) {
    final String text = value.toStringAsFixed(digits);
    evidence[key] = digits == 0 ? int.parse(text) : double.parse(text);
    return evidence[key].toString();
  }

  String percent(String key, double ratio) => '${number(key, 100 * ratio)}%';

  String count(String key, int value, String singular, [String? plural]) =>
      '${number(key, value)} '
      '${value == 1 ? singular : plural ?? '${singular}s'}';

  bool get isEmpty => _text.isEmpty;

  ReportSection section(ReportSectionKind kind, String title) => ReportSection(
        kind: kind,
        title: title,
        text: _text.toString(),
        evidence: Map<String, num>.unmodifiable(evidence),
      );
}

String _provenanceLabel(ReferenceMotion reference) => reference.isMeasured
    ? 'Compared with measurements from the exercise video'
    : 'Compared with a draft movement guide';

String _guideName(ReferenceMotion reference) =>
    reference.isMeasured ? 'the exercise video' : 'the movement guide';

/// Report for a session that supports no measurements. It explains what
/// happened and how to fix it, and it contains no numbers.
SessionReport _unmeasuredReport(MovementComparison comparison) {
  final ExerciseWording wording = wordingFor(comparison.reference.exerciseId);
  final _Prose overview = _Prose();
  final _Prose limits = _Prose();
  final String headline;
  final String confidenceReason;
  if (comparison.confidence == ConfidenceLevel.insufficient) {
    headline = 'We could not see enough to give you fair feedback';
    confidenceReason = 'The recording did not show the movement clearly '
        'enough to measure.';
    overview.add(
      'Thank you for recording your ${wording.plural}. This time the picture '
      'was not clear enough to measure them, so we have left out every score '
      'and comparison.',
    );
    if (comparison.reasons.contains(ReasonCode.lowSamplingRate)) {
      limits.add(
        'The phone processed too few pictures each second to follow the '
        'movement. Closing other apps and letting the phone cool down usually '
        'helps.',
      );
    }
    if (comparison.reasons.contains(ReasonCode.noFrames) ||
        comparison.reasons.contains(ReasonCode.lowRequiredLandmarkCoverage)) {
      limits.add(
        '${wording.limbs == 'arms' ? 'Your shoulders, hands, and hips' : 'Your hips, knees, and feet'} '
        'need to stay in the picture for the whole recording. Try standing '
        'the phone a little further away, at about chest height, with light '
        'in front of you.',
      );
    }
    if (comparison.reasons.contains(ReasonCode.poseDiscontinuity)) {
      limits.add(
        'The tracking also jumped, which can happen when another person is in '
        'view. It helps to be alone in the picture.',
      );
    }
  } else if (comparison.match == ExerciseMatch.different) {
    final String? likely = comparison.likelyExerciseId;
    headline = 'This looked like a different exercise';
    confidenceReason = 'The movement did not follow the pattern of '
        '${wording.plural}.';
    overview.add(
      'We were looking for ${wording.plural}, and the movement in this '
      'recording followed a different pattern.',
    );
    if (likely != null) {
      overview.add('It came closer to ${wordingFor(likely).plural}.');
    }
    overview.add(
      'We have left out the scores, because comparing it with '
      '${wording.plural} would not be fair to you.',
    );
    limits.add(
      'If you did mean to do ${wording.plural}, watch the demonstration once '
      'more and check that your whole body is in the picture before you '
      'start.',
    );
  } else {
    final Set<DiscardReason> seen = <DiscardReason>{
      for (final DiscardedMovement movement in comparison.discarded)
        movement.reason,
    };
    headline = 'No complete ${wording.plural} to measure yet';
    confidenceReason = 'You were in view, and no complete movement was found.';
    overview.add(
      'We could see you, and we did not find a complete movement from start '
      'to finish and back.',
    );
    if (seen.contains(DiscardReason.oneSideOnly)) {
      overview.add(
        'Mostly one side was moving. This exercise uses both ${wording.limbs} '
        'together.',
      );
    } else if (seen.contains(DiscardReason.tooQuick)) {
      overview.add('Some movements went by too quickly to follow.');
    } else if (seen.contains(DiscardReason.tooSmall)) {
      overview.add('Some smaller movements were there, which is a good start.');
    }
    limits.add(
      seen.contains(DiscardReason.tooQuick)
          ? wording.slowerTip
          : wording.largerTip,
    );
  }
  limits.add(_safetySentence);
  return SessionReport(
    exerciseId: comparison.reference.exerciseId,
    headline: headline,
    overview: overview.section(ReportSectionKind.overview, 'Overview'),
    sections: <ReportSection>[
      limits.section(ReportSectionKind.limits, 'For next time'),
    ],
    focusPoints: const <ReportFocus>[],
    repetitions: const <ReportRepetition>[],
    confidence: comparison.confidence == ConfidenceLevel.insufficient
        ? ConfidenceLevel.insufficient
        : ConfidenceLevel.partial,
    confidenceReason: confidenceReason,
    match: comparison.match,
    likelyExerciseId: comparison.likelyExerciseId,
    provenance: comparison.reference.provenance,
    provenanceLabel: _provenanceLabel(comparison.reference),
    score: null,
  );
}

const String _safetySentence = 'Move only as far as feels comfortable, and '
    'stop if you feel pain, dizzy, or unwell.';

final class _ReportBuilder {
  _ReportBuilder(this.comparison)
      : wording = wordingFor(comparison.reference.exerciseId),
        reps = comparison.repetitions;

  final MovementComparison comparison;
  final ExerciseWording wording;
  final List<RepetitionComparison> reps;

  late final double range = comparison.rangeRatio!;
  late final double tempo = comparison.tempoRatio!;
  late final double? hesitation = comparison.hesitation;
  late final (double, double)? sides = comparison.sideRangesDeg;
  late final double? sideRatio = sides == null
      ? null
      : math.min(sides!.$1, sides!.$2) / math.max(sides!.$1, sides!.$2);
  late final String guide = _guideName(comparison.reference);

  /// Number of repetitions in the first and last groups that are compared.
  late final int groupSize = reps.length ~/ 2;
  late final double firstRange = _meanRange(reps.take(groupSize));
  late final double lastRange = _meanRange(reps.skip(reps.length - groupSize));

  /// Late range as a share of early range. Three repetitions are the fewest
  /// that can show a direction.
  late final double? sequence = reps.length < 3 ? null : lastRange / firstRange;

  /// Steady choice between equivalent phrasings, so that two different
  /// sessions rarely read the same.
  late final int _seed = reps.length * 7 +
      (100 * range).round() * 3 +
      (100 * tempo).round() +
      comparison.durationS.round();

  String _vary(List<String> options, [int offset = 0]) =>
      options[(_seed + offset) % options.length];

  static double _meanRange(Iterable<RepetitionComparison> group) {
    double total = 0;
    int count = 0;
    for (final RepetitionComparison rep in group) {
      total += rep.rangeRatio;
      count += 1;
    }
    return count == 0 ? 0 : total / count;
  }

  /// Repeated same-side movement in an exercise that switches sides.
  bool get _onlyOneDirection {
    final Set<String> seen = <String>{
      for (final RepetitionComparison rep in reps) rep.side,
    };
    return comparison.laterality != ExerciseLaterality.bilateralSync &&
        reps.length >= 3 &&
        seen.length == 1 &&
        seen.single != 'both';
  }

  SessionReport build() {
    final List<ReportFocus> focus = _focusPoints();
    final int best = _bestIndex();
    final int? attention = _attentionIndex(best);
    return SessionReport(
      exerciseId: comparison.reference.exerciseId,
      headline: _headline(focus),
      overview: _overview(),
      sections: <ReportSection>[
        for (final ReportSection? section in <ReportSection?>[
          _strengths(best),
          _range(attention),
          _timing(),
          _steadiness(),
          _sides(),
          _sequence(),
          _form(),
          _limits(),
        ])
          if (section != null) section,
      ],
      focusPoints: focus,
      repetitions: <ReportRepetition>[
        for (int index = 0; index < reps.length; index += 1)
          _repetition(index, best: best, attention: attention),
      ],
      confidence: comparison.confidence,
      confidenceReason: _confidenceReason(),
      match: comparison.match,
      likelyExerciseId: null,
      provenance: comparison.reference.provenance,
      provenanceLabel: _provenanceLabel(comparison.reference),
      score: comparison.score,
    );
  }

  String _headline(List<ReportFocus> focus) {
    if (comparison.match == ExerciseMatch.unsure) {
      return 'A first look at your ${wording.plural}';
    }
    if (focus.isEmpty) {
      return _vary(<String>[
        'Full, steady ${wording.plural}',
        'A strong set of ${wording.plural}',
        'Your ${wording.plural} looked great',
      ]);
    }
    return switch (focus.first.code) {
      'range' => _vary(<String>[
          'A good set, with room to move bigger',
          'Nice work, and there is room to grow each movement',
        ]),
      'pace' => 'Good movements, ready for a calmer pace',
      'side_lean' => 'Good effort, with one thing to watch in your posture',
      'sequence' => 'A strong start that eased off toward the end',
      'sides' => 'Good work, with one side doing a little less',
      'steadiness' => 'Good size, and smoother is the next step',
      'smaller' => 'Plenty of movement, and smaller is fine here',
      _ => 'Good work, with one detail to refine',
    };
  }

  ReportSection _overview() {
    final _Prose prose = _Prose();
    prose.add(
      'You completed ${_repCount(prose)} in '
      '${prose.number('duration_s', comparison.durationS)} seconds.',
    );
    prose.add(
      range >= _fullRange
          ? 'Your typical movement reached '
              '${prose.percent('range_percent', range)} of the size shown in '
              '$guide, so you are working through the full movement.'
          : range >= _shortRange
              ? 'Your typical movement reached '
                  '${prose.percent('range_percent', range)} of the size shown '
                  'in $guide, which is close.'
              : 'Your typical movement reached '
                  '${prose.percent('range_percent', range)} of the size shown '
                  'in $guide.',
    );
    if (comparison.match == ExerciseMatch.unsure) {
      prose.add(
        'We are not certain that every movement was one of the '
        '${wording.plural}, so please read this as a rough guide.',
      );
    }
    return prose.section(ReportSectionKind.overview, 'Overview');
  }

  String _repCount(_Prose prose) {
    final String count = prose.number('repetitions', reps.length);
    return reps.length == 1
        ? '$count repetition of the ${wording.plural}'
        : '$count ${wording.plural}';
  }

  ReportSection? _strengths(int best) {
    final _Prose prose = _Prose();
    if (range >= _fullRange && range <= _farPastRange) {
      prose.add(
        _vary(<String>[
          'You used the full range of the movement, and that matters most '
              'here.',
          'The size of your movement was excellent.',
          'Your movements were big and complete.',
        ]),
      );
    }
    if (tempo >= _quickTempo && tempo <= _slowTempo) {
      prose.add(
        tempo >= 0.8 && tempo <= 1.25
            ? _vary(<String>[
                'Your pace was calm and close to $guide.',
                'You kept a comfortable pace throughout.',
              ], 1)
            : 'Your pace was comfortable.',
      );
    }
    if ((hesitation ?? 1) <= _steady) {
      prose.add(
        _vary(<String>[
          'Each movement flowed without stops.',
          'The movement looked smooth from start to finish.',
        ], 2),
      );
    }
    if ((sideRatio ?? 0) >= _evenSides) {
      prose.add('Your left and right sides worked evenly.');
    }
    if ((sequence ?? 0) >= 0.95) {
      prose.add('You kept the size up to the last repetition.');
    }
    if (reps.length >= 2) {
      final RepetitionComparison top = reps[best];
      prose.add(
        'Your best one was number '
        '${prose.number('best_repetition', top.index)}, about '
        '${prose.count('best_at_s', (top.peakMs / 1000).round(), 'second')} '
        'into the recording, and it reached '
        '${prose.percent('best_range_percent', top.rangeRatio)} of the '
        'guide size.',
      );
    }
    if (prose.isEmpty) {
      prose.add(
        'You completed a whole movement from start to finish, and that is '
        'the foundation for everything else.',
      );
    }
    return prose.section(ReportSectionKind.strengths, 'What went well');
  }

  ReportSection _range(int? attention) {
    final _Prose prose = _Prose();
    final double romDeg = range * comparison.reference.romDeg;
    prose.add(
      'A typical repetition moved through '
      '${prose.number('range_deg', romDeg)} degrees, and $guide shows '
      '${prose.number('reference_deg', comparison.reference.romDeg)}.',
    );
    final List<double> ratios = <double>[
      for (final RepetitionComparison rep in reps) rep.rangeRatio,
    ];
    final double low = ratios.reduce(math.min);
    final double high = ratios.reduce(math.max);
    if (reps.length >= 3) {
      prose.add(
        (100 * high).round() == (100 * low).round()
            ? 'Every repetition was the same size.'
            : high - low <= 0.12
                ? 'The size stayed very consistent, between '
                    '${prose.percent('smallest_percent', low)} and '
                    '${prose.percent('largest_percent', high)}.'
                : 'Individual repetitions ranged from '
                    '${prose.percent('smallest_percent', low)} to '
                    '${prose.percent('largest_percent', high)}.',
      );
    }
    if (range < _shortRange && attention != null) {
      final RepetitionComparison rep = reps[attention];
      prose.add(
        'Number ${prose.number('attention_repetition', rep.index)}, about '
        '${prose.count('attention_at_s', (rep.peakMs / 1000).round(), 'second')} '
        'in, has the most room to grow.',
      );
    } else if (range > _farPastRange) {
      prose.add(
        'That is well past the guide. A smaller movement is enough for this '
        'exercise.',
      );
    }
    return prose.section(ReportSectionKind.range, 'Size of the movement');
  }

  ReportSection? _timing() {
    final double? out = comparison.outS;
    final double? hold = comparison.holdS;
    final double? back = comparison.backS;
    final _Prose prose = _Prose();
    prose.add(
      'The moving part of each repetition took about '
      '${prose.number('repetition_s', comparison.durationPerRepetitionS!, digits: 1)} '
      'seconds, and $guide takes '
      '${prose.number('reference_s', comparison.reference.tempoS, digits: 1)}.',
    );
    if (tempo < _quickTempo) {
      prose.add('That is a quicker pace than the guide.');
    } else if (tempo > _slowTempo) {
      prose.add('That is slower than the guide, and there is no need to rush.');
    }
    if (out != null && hold != null && back != null) {
      prose.add(
        'You spent ${prose.number('out_s', out, digits: 1)} seconds '
        '${wording.outward} and '
        '${prose.number('back_s', back, digits: 1)} seconds ${wording.back}.',
      );
      if (_returnsQuickly) {
        prose.add('The way back was noticeably faster than the way out.');
      } else if (back > 1.4 * out) {
        prose.add('Taking your time on the way back shows good control.');
      } else {
        prose.add('Going out and coming back took a similar time.');
      }
      if (hold >= 0.8) {
        prose.add(
          'You also stayed near the top for '
          '${prose.number('hold_s', hold, digits: 1)} seconds.',
        );
      }
    }
    return prose.section(ReportSectionKind.timing, 'Timing');
  }

  bool get _returnsQuickly {
    final double? out = comparison.outS;
    final double? back = comparison.backS;
    return out != null && back != null && back < 0.6 * out && back < 1;
  }

  ReportSection? _steadiness() {
    final double? value = hesitation;
    if (value == null) {
      return null;
    }
    final _Prose prose = _Prose();
    prose.add(
      value <= 0.05
          ? 'The movement kept going the whole way, with no real pauses on '
              'the way out or back.'
          : 'The movement slowed almost to a stop, or reversed, for '
              '${prose.percent('paused_percent', value)} of the time you were '
              'moving.',
    );
    if (value > 0.05 && value <= _steady) {
      prose.add('Pauses that short are part of any natural movement.');
    } else if (value > _steady && value <= _unsteady) {
      prose.add('A few small pauses like that are normal.');
    } else if (value > _unsteady) {
      prose.add('Joining those parts into one sweep is a good next step.');
    }
    return prose.section(ReportSectionKind.steadiness, 'Steadiness');
  }

  ReportSection? _sides() {
    final _Prose prose = _Prose();
    if (_onlyOneDirection) {
      prose.add(
        'All ${prose.number('repetitions', reps.length)} repetitions went to '
        'your ${reps.first.side} side. This exercise is meant to use both '
        'sides in turn.',
      );
      return prose.section(ReportSectionKind.sides, 'Left and right');
    }
    if (sides == null) {
      return null;
    }
    final (double left, double right) = sides!;
    prose.add(
      'Your left ${wording.limb} moved through '
      '${prose.number('left_deg', left)} degrees and your right through '
      '${prose.number('right_deg', right)}.',
    );
    final double ratio = sideRatio!;
    final String smaller = left < right ? 'left' : 'right';
    if (ratio >= _evenSides) {
      prose.add('That is nicely balanced.');
    } else {
      prose.add(
        'Your $smaller side covered '
        '${prose.percent('side_percent', ratio)} of what the other side did.',
      );
      prose.add(
        ratio >= _unevenSides
            ? 'A small difference like this is common.'
            : 'Many people have one side that does less, and practice is a '
                'good time to give it a little attention.',
      );
    }
    return prose.section(ReportSectionKind.sides, 'Left and right');
  }

  ReportSection? _sequence() {
    final double? ratio = sequence;
    if (ratio == null) {
      return null;
    }
    final _Prose prose = _Prose();
    if (groupSize == 1) {
      prose.add(
        'Your first repetition reached '
        '${prose.percent('first_percent', firstRange)} of the guide size and '
        'your last reached ${prose.percent('last_percent', lastRange)}.',
      );
    } else {
      prose.add(
        'Your first ${prose.number('group_size', groupSize)} repetitions '
        'averaged ${prose.percent('first_percent', firstRange)} of the guide '
        'size and your last $groupSize averaged '
        '${prose.percent('last_percent', lastRange)}.',
      );
    }
    if (ratio < _declining) {
      prose.add(
        'The movements became smaller as the set went on. That happens to '
        'many people, and a short rest often helps.',
      );
    } else if (ratio > _growing) {
      prose.add('You grew into the movement as you went, which is great.');
    } else {
      prose.add('You held your size well from start to finish.');
    }
    return prose.section(
      ReportSectionKind.sequence,
      'From first to last',
    );
  }

  ReportSection? _form() {
    final _Prose prose = _Prose();
    for (final FormSummary form in comparison.form) {
      final String where = form.repetitions == reps.length
          ? 'throughout'
          : 'in ${prose.number('${form.issue.code}_repetitions', form.repetitions)} '
              'of ${prose.number('repetitions', reps.length)} repetitions';
      switch (form.issue) {
        case FormIssue.sideLean:
          prose.add(
            'Your upper body tilted '
            '${form.side == 'both' ? 'sideways' : 'toward your ${form.side}'} '
            'by about ${prose.number('side_lean_deg', form.observedDeg)} '
            'degrees $where.',
          );
        case FormIssue.bentElbow:
          prose.add(
            '${form.side == 'both' ? 'Your elbows' : 'Your ${form.side} elbow'} '
            'stayed more bent than in $guide $where. The angle was about '
            '${prose.number('elbow_deg', form.observedDeg)} degrees, and the '
            'guide shows '
            '${prose.number('elbow_reference_deg', form.expectedDeg)}.',
          );
        case FormIssue.bentKnee:
          prose.add(
            '${form.side == 'both' ? 'Your knee' : 'Your ${form.side} knee'} '
            'bent by about ${prose.number('knee_bend_deg', form.observedDeg)} '
            'degrees as the leg lifted, $where.',
          );
      }
    }
    if (prose.isEmpty) {
      final bool elbows = comparison.reference.series.keys.any(
            (String name) => name.startsWith('elbow_angle'),
          ) &&
          comparison.elbowsVisible;
      if (comparison.reference.exerciseId == 'seated_lateral_trunk_lean') {
        return null;
      }
      prose.add(
        elbows
            ? 'Your arms kept the shape shown in $guide, and we saw no extra '
                'lean to either side.'
            : 'We saw no extra lean to either side.',
      );
    }
    return prose.section(ReportSectionKind.form, 'Form');
  }

  /// Rank the possible focus points and keep the most useful ones.
  List<ReportFocus> _focusPoints() {
    final Map<FormIssue, FormSummary> form = <FormIssue, FormSummary>{
      for (final FormSummary summary in comparison.form) summary.issue: summary,
    };
    final List<ReportFocus> points = <ReportFocus>[];
    void add(
      String code,
      String title,
      String suggestion,
      Map<String, num> evidence,
    ) =>
        points.add(
          ReportFocus(
            code: code,
            title: title,
            suggestion: suggestion,
            evidence: evidence,
          ),
        );

    // Posture leads for standing exercises, where a lean affects balance.
    // For seated exercises the size of the movement comes first.
    void posture() {
      if (form[FormIssue.sideLean] case final FormSummary summary) {
        add('side_lean', 'Stay tall', wording.uprightTip, <String, num>{
          'side_lean_deg': summary.observedDeg.round(),
        });
      }
    }

    void size() {
      if (range < _shortRange + 0.05) {
        add('range', 'Move a little bigger', wording.largerTip, <String, num>{
          'range_percent': (100 * range).round(),
        });
      } else if (range > _farPastRange) {
        add(
          'smaller',
          'Keep it comfortable',
          'Try a slightly smaller movement and keep it easy from start to '
              'finish.',
          <String, num>{'range_percent': (100 * range).round()},
        );
      }
    }

    if (wording.standing) {
      posture();
      size();
    } else {
      size();
      posture();
    }
    if (_onlyOneDirection) {
      add(
        'switch_sides',
        'Use both sides',
        'Start your next set with your '
            '${reps.first.side == 'left' ? 'right' : 'left'} side, then '
            'switch after every repetition.',
        <String, num>{'repetitions': reps.length},
      );
    }
    if (tempo < _quickTempo) {
      add('pace', 'Slow it down', wording.slowerTip, <String, num>{
        'tempo_percent': (100 * tempo).round(),
      });
    }
    if ((sequence ?? 1) < _declining) {
      add(
        'sequence',
        'Keep the last ones big',
        'Rest for a few breaths halfway through the set, then make the next '
            'repetition as big as your first.',
        <String, num>{'last_first_percent': (100 * sequence!).round()},
      );
    }
    if (sideRatio != null && sideRatio! < _unevenSides) {
      final String smaller = sides!.$1 < sides!.$2 ? 'left' : 'right';
      add(
        'sides',
        'Invite your $smaller side in',
        comparison.laterality == ExerciseLaterality.bilateralSync
            ? 'Start both ${wording.limbs} at the same moment, and let your '
                '$smaller side set the pace.'
            : 'Give your $smaller side an extra moment to finish its '
                'movement before you switch.',
        <String, num>{'side_percent': (100 * sideRatio!).round()},
      );
    }
    if (form[FormIssue.bentElbow] case final FormSummary summary) {
      add(
        'bent_elbow',
        'Reach long',
        'Imagine reaching out through your fingertips as your arms rise, and '
            'let your elbows stay soft and long.',
        <String, num>{'elbow_deg': summary.observedDeg.round()},
      );
    }
    if (form[FormIssue.bentKnee] case final FormSummary summary) {
      add(
        'bent_knee',
        'Keep the leg long',
        'Hold your support, and lift the leg a little less if that helps you '
            'keep the knee long.',
        <String, num>{'knee_bend_deg': summary.observedDeg.round()},
      );
    }
    if (tempo >= _quickTempo && _returnsQuickly) {
      add(
        'return_pace',
        'Slow the way back',
        'Take as long ${wording.back} as you do ${wording.outward}.',
        <String, num>{
          'out_s': double.parse(comparison.outS!.toStringAsFixed(1)),
          'back_s': double.parse(comparison.backS!.toStringAsFixed(1)),
        },
      );
    }
    if ((hesitation ?? 0) > _unsteady) {
      add(
        'steadiness',
        'One smooth sweep',
        'Breathe out slowly as you move, and let the whole movement ride on '
            'that one breath.',
        <String, num>{'paused_percent': (100 * hesitation!).round()},
      );
    }
    return points
        .take(comparison.confidence == ConfidenceLevel.high ? 2 : 1)
        .toList(growable: false);
  }

  ReportSection _limits() {
    final _Prose prose = _Prose();
    final Map<DiscardReason, int> counts = <DiscardReason, int>{};
    for (final DiscardedMovement movement in comparison.discarded) {
      counts.update(movement.reason, (int n) => n + 1, ifAbsent: () => 1);
    }
    void left(DiscardReason reason, String because) {
      final int? count = counts[reason];
      if (count != null) {
        prose.add(
          '${prose.count('${reason.code}_count', count, 'movement')} '
          '${count == 1 ? 'was' : 'were'} left out of these results because '
          '$because.',
        );
      }
    }

    left(
      DiscardReason.trackingGap,
      'the camera lost sight of you partway through',
    );
    left(
      DiscardReason.recordingEdge,
      'the recording started or stopped during it',
    );
    left(DiscardReason.oneSideOnly, 'mostly one side was moving');
    left(DiscardReason.tooQuick, 'it went by too quickly to measure fairly');
    left(DiscardReason.tooSlow, 'it took much longer than the others');
    left(
      DiscardReason.differentMovement,
      'it did not look like the others',
    );
    if (comparison.coverage < 0.95) {
      prose.add(
        'You were clearly in view for '
        '${prose.percent('coverage_percent', comparison.coverage)} of the '
        'recording.',
      );
    }
    if (!comparison.sidesComparable &&
        comparison.laterality != ExerciseLaterality.none) {
      prose.add(
        'You were turned partly away from the camera, so left and right were '
        'not compared.',
      );
    }
    if (!comparison.elbowsVisible) {
      prose.add('Your elbows were hidden too often to comment on them.');
    }
    prose.add(
      comparison.reference.isMeasured
          ? 'A camera in front of you cannot judge forward and backward '
              'leaning well, so we leave that out.'
          : 'This exercise is compared with a drawn guide that has not been '
              'measured on a person yet, so treat the comparisons as '
              'approximate.',
    );
    prose.add('The camera also cannot tell how the movement felt.');
    prose.add(_safetySentence);
    return prose.section(
      ReportSectionKind.limits,
      'What the camera could not see',
    );
  }

  String _confidenceReason() {
    final List<ReasonCode> reasons = comparison.reasons;
    if (reasons.contains(ReasonCode.uncertainExercise)) {
      return 'Some movements did not clearly follow the pattern of '
          '${wording.plural}.';
    }
    if (reasons.contains(ReasonCode.poseDiscontinuity)) {
      return 'The tracking jumped during the recording, so the affected '
          'moments were left out.';
    }
    if (reasons.contains(ReasonCode.incompleteSessionTracking)) {
      return 'Part of the recording could not be tracked.';
    }
    if (reasons.contains(ReasonCode.singleRep) ||
        reasons.contains(ReasonCode.insufficientRepsForSequence)) {
      return 'There were only a few repetitions to compare.';
    }
    return 'You were clearly in view, and every repetition was measured.';
  }

  int _bestIndex() {
    int best = 0;
    for (int index = 1; index < reps.length; index += 1) {
      final double difference =
          reps[index].score.overall - reps[best].score.overall;
      if (difference > 0.5 ||
          (difference.abs() <= 0.5 &&
              reps[index].rangeRatio > reps[best].rangeRatio)) {
        best = index;
      }
    }
    return best;
  }

  int? _attentionIndex(int best) {
    int? lowest;
    for (int index = 0; index < reps.length; index += 1) {
      if (index != best &&
          (lowest == null ||
              reps[index].score.overall < reps[lowest].score.overall)) {
        lowest = index;
      }
    }
    return lowest != null && reps[lowest].score.overall < 85 ? lowest : null;
  }

  ReportRepetition _repetition(
    int index, {
    required int best,
    required int? attention,
  }) {
    final RepetitionComparison rep = reps[index];
    return ReportRepetition(
      index: rep.index,
      startMs: rep.startMs,
      peakMs: rep.peakMs,
      endMs: rep.endMs,
      side: rep.side,
      rangeRatio: rep.rangeRatio,
      leftDeg: rep.leftDeg,
      rightDeg: rep.rightDeg,
      durationS: rep.durationS,
      tempoRatio: rep.tempoRatio,
      note: _note(rep),
      isBest: reps.length > 1 && index == best,
      needsAttention: index == attention,
    );
  }

  /// The most useful short remark about one repetition.
  String _note(RepetitionComparison rep) {
    final Set<FormIssue> issues = <FormIssue>{
      for (final FormObservation observation in rep.form) observation.issue,
    };
    final ExerciseRepScore score = rep.score;
    if (issues.contains(FormIssue.sideLean)) {
      return 'Your upper body tilted to the side.';
    }
    if (score.rangeScore < correctionThreshold) {
      return 'Smaller than the guide.';
    }
    if (rep.tempoRatio < _quickTempo) {
      return 'A little quick.';
    }
    if (issues.contains(FormIssue.bentElbow)) {
      return 'Your elbows stayed bent.';
    }
    if (issues.contains(FormIssue.bentKnee)) {
      return 'The lifted knee bent.';
    }
    if ((rep.sideRatio ?? 1) < 0.7) {
      return rep.leftDeg! < rep.rightDeg!
          ? 'Your left side did less.'
          : 'Your right side did less.';
    }
    if ((rep.hesitation ?? 0) > _unsteady) {
      return 'Paused along the way.';
    }
    if (rep.rangeRatio >= _fullRange) {
      return rep.tempoRatio > _slowTempo
          ? 'Full size, and nicely unhurried.'
          : 'Full size and well paced.';
    }
    return 'Close to full size.';
  }
}
