/// Writes a detailed session report from measured evidence.
///
/// The report is deterministic and built on the device. Every sentence is a
/// fixed template chosen by the measurements, and every number in a sentence
/// is taken from the evidence map stored next to it.
///
/// Each observation appears once. A difference that becomes a focus point is
/// described there, and the section on the same subject leaves it out.
library;

import 'dart:math' as math;

import 'comparison.dart';
import 'confidence.dart';
import 'discarded_movement.dart';
import 'exercise_specs.dart';
import 'exercise_wording.dart';
import 'movement_form.dart';
import 'movement_pattern.dart';
import 'reference_motion.dart';
import 'scoring.dart';

enum ReportSectionKind {
  overview,

  /// Only in reports that an earlier version stored.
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

/// One difference from the reference, with one practical suggestion.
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

  /// The subject, such as "Range of motion".
  final String title;

  /// What was observed, then what to try.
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
      provenanceLabel: _provenanceLabel(
        isMeasured:
            json['provenance'] == ReferenceProvenance.measuredFootage.name,
      ),
      score: (json['score'] as num?)?.toDouble(),
    );
  }

  final String exerciseId;

  /// One sentence on how the session compared with the reference.
  final String headline;

  /// What the person completed.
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

  /// What the movement was compared with, as a sentence without its period.
  final String provenanceLabel;

  /// The [movementMatchScore] of the repetitions.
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
///
/// [usualRomDeg] is the range that this person usually reaches in the exercise.
/// The report does not ask for more range when the session came close to it.
SessionReport buildSessionReport(
  MovementComparison comparison, {
  double? usualRomDeg,
}) =>
    comparison.isMeasurable
        ? _ReportBuilder(comparison, usualRomDeg).build()
        : _unmeasuredReport(comparison);

// Limits that decide which observations are worth a sentence. They sit well
// outside the variation of the reference footage.
const double _fullRange = 0.9;
const double _shortRange = 0.8;
const double _farPastRange = 1.5;

/// Above this a repetition is no longer described as similar in range. It
/// still earns full marks up to [_farPastRange].
const double _largerRange = 1.15;
const double _quickTempo = 0.75;
const double _slowTempo = 1.5;
const double _evenSides = 0.88;
const double _consistentLow = 0.88;
const double _consistentHigh = 1.1;

/// The smallest range as a share of the largest from which on the range was
/// the same throughout. Two measurements of one movement can differ by a fifth.
const double _evenRange = 0.8;

/// A difference between sides, or between the start and the end of a session,
/// is described only below this ratio and with at least [_clearRepetitions].
/// Two measurements of the same movement can differ by a fifth.
const double _clearDifference = 0.7;
const int _clearRepetitions = 4;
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

String _provenanceLabel({required bool isMeasured}) => isMeasured
    ? 'Your movement was compared with measurements from the reference video'
    : 'Your movement was compared with an estimated reference movement';

/// Report for a session that supports no measurements. It explains what
/// happened and how to fix it, and it contains no numbers.
SessionReport _unmeasuredReport(MovementComparison comparison) {
  final ExerciseWording wording = wordingFor(comparison.reference.exerciseId);
  final _Prose overview = _Prose();
  final _Prose limits = _Prose();
  final String headline;
  final String confidenceReason;
  if (comparison.confidence == ConfidenceLevel.insufficient) {
    headline = 'The movement could not be measured';
    confidenceReason = 'The recording did not show the movement clearly '
        'enough to measure.';
    overview.add(
      'Your ${wording.plural} were not clearly visible in the recording, so '
      'there is no score.',
    );
    if (comparison.reasons.contains(ReasonCode.lowSamplingRate)) {
      limits.add(
        'The phone could not process the video quickly enough to measure your '
        'movement. Wait a few minutes before you try again.',
      );
    }
    if (comparison.reasons.contains(ReasonCode.noFrames) ||
        comparison.reasons.contains(ReasonCode.lowRequiredLandmarkCoverage)) {
      limits.add(
        'Keep your '
        '${wording.limbs == 'arms' ? 'shoulders, hands, and hips' : 'hips, knees, and feet'} '
        'in view for the whole recording. It may help to place the '
        'phone farther away, at about chest height, with light in front of '
        'you.',
      );
    }
    if (comparison.reasons.contains(ReasonCode.poseDiscontinuity)) {
      limits.add(
        'Body tracking was interrupted, which can happen when another person '
        'is in view. Make sure you are the only person in view.',
      );
    }
  } else if (comparison.match == ExerciseMatch.different) {
    final String? likely = comparison.likelyExerciseId;
    headline = 'This looked like a different exercise';
    confidenceReason = 'The movement did not follow the pattern of '
        '${wording.plural}.';
    overview.add(
      'The movement in this recording did not follow the pattern of '
      '${wording.plural}, so there is no score.',
    );
    if (likely != null) {
      overview.add('It was closer to ${wordingFor(likely).plural}.');
    }
    limits.add(
      'If you were doing ${wording.plural}, watch the demonstration again and '
      'check that your whole body is in view before you start.',
    );
  } else {
    final Set<DiscardReason> seen = <DiscardReason>{
      for (final DiscardedMovement movement in comparison.discarded)
        movement.reason,
    };
    headline = 'No complete repetitions were found';
    confidenceReason = 'You were in view, but no complete repetition was '
        'found.';
    overview.add(
      'You were in view, but none of the movements could be counted as '
      'complete ${wording.plural}.',
    );
    if (seen.contains(DiscardReason.oneSideOnly)) {
      overview.add('Most of the movement was on one side.');
      limits.add(
        'This exercise uses both ${wording.limbs} together.',
      );
    } else if (seen.contains(DiscardReason.tooQuick)) {
      overview.add('Some movements were too fast to measure.');
      limits.add(wording.slowerTip);
    } else if (seen.contains(DiscardReason.tooSmall)) {
      overview.add('Some movements were too small to count.');
      limits.add(wording.largerTip);
    } else {
      limits.add(
        'Follow the demonstration from the starting position to the end of '
        'the movement and back.',
      );
    }
  }
  limits.add(_safetySentence);
  return SessionReport(
    exerciseId: comparison.reference.exerciseId,
    headline: headline,
    overview: overview.section(ReportSectionKind.overview, 'Overview'),
    sections: <ReportSection>[
      limits.section(ReportSectionKind.limits, 'Before you try again'),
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
    provenanceLabel:
        _provenanceLabel(isMeasured: comparison.reference.isMeasured),
    score: null,
  );
}

const String _safetySentence = 'Move within a comfortable range, and stop if '
    'you feel pain, dizziness, or shortness of breath.';

final class _ReportBuilder {
  _ReportBuilder(this.comparison, this.usualRomDeg)
      : wording = wordingFor(comparison.reference.exerciseId),
        reps = comparison.repetitions;

  final MovementComparison comparison;
  final double? usualRomDeg;
  final ExerciseWording wording;
  final List<RepetitionComparison> reps;

  late final double range = comparison.rangeRatio!;
  late final double tempo = comparison.tempoRatio!;
  late final double? hesitation = comparison.hesitation;
  late final (double, double)? sides = comparison.sideRangesDeg;
  late final double? sideRatio = sides == null
      ? null
      : math.min(sides!.$1, sides!.$2) / math.max(sides!.$1, sides!.$2);

  /// What the person was compared with. Only footage may be called a video.
  late final String reference = comparison.reference.isMeasured
      ? 'the reference video'
      : 'the reference movement';
  late final String referenceRange = comparison.reference.isMeasured
      ? 'the range in the reference video'
      : 'the reference range';

  /// Number of repetitions in the first and last groups that are compared.
  late final int groupSize = reps.length ~/ 2;
  late final double firstRange = _meanRange(reps.take(groupSize));
  late final double lastRange = _meanRange(reps.skip(reps.length - groupSize));

  /// Late range as a share of early range. Three repetitions are the fewest
  /// that can show a direction.
  late final double? sequence = reps.length < 3 ? null : lastRange / firstRange;

  /// Whether there is enough evidence to describe a difference within the
  /// session. A sentence about a smaller side or a fading movement can worry
  /// someone, so an unclear one is left out.
  bool get _canCompareWithin =>
      comparison.confidence == ConfidenceLevel.high &&
      reps.length >= _clearRepetitions;

  late final bool _sidesDiffer =
      _canCompareWithin && sideRatio != null && sideRatio! < _clearDifference;
  late final bool _declines =
      _canCompareWithin && sequence != null && sequence! < _clearDifference;
  late final bool _grows =
      _canCompareWithin && sequence != null && sequence! > 1 / _clearDifference;

  /// Whether the range was as large as this person usually makes it.
  bool get _isUsualRange =>
      usualRomDeg != null &&
      range * comparison.reference.romDeg >= usualRangeShare * usualRomDeg!;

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

  /// Codes of the differences that the focus points describe.
  late final Set<String> _inFocus;

  SessionReport build() {
    final List<ReportFocus> focus = _focusPoints();
    _inFocus = <String>{for (final ReportFocus point in focus) point.code};
    final int best = _bestIndex();
    final int? attention = _attentionIndex(best);
    return SessionReport(
      exerciseId: comparison.reference.exerciseId,
      headline: _headline(),
      overview: _overview(),
      sections: <ReportSection>[
        for (final ReportSection? section in <ReportSection?>[
          _range(),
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
      provenanceLabel:
          _provenanceLabel(isMeasured: comparison.reference.isMeasured),
      score: movementMatchScore(
        <double>[
          for (final RepetitionComparison rep in reps) rep.score.overall
        ],
        isMeasured: comparison.reference.isMeasured,
      ),
    );
  }

  String _headline() {
    if (comparison.match == ExerciseMatch.unsure) {
      return 'Some repetitions may have been a different exercise.';
    }
    final String subject =
        reps.length == 1 ? 'Your repetition' : 'Your ${wording.plural}';
    return switch (comparison.score!) {
      >= 88 => '$subject closely matched the reference movement.',
      >= 75 => '$subject came close to the reference movement.',
      >= 50 => '$subject partly matched the reference movement.',
      _ => '$subject differed from the reference movement.',
    };
  }

  ReportSection _overview() {
    final _Prose prose = _Prose();
    prose.add(
      'You completed ${_repCount(prose)} in '
      '${prose.count('duration_s', comparison.durationS.round(), 'second')}.',
    );
    if (comparison.match == ExerciseMatch.unsure) {
      prose.add('Treat these results as approximate.');
    }
    return prose.section(ReportSectionKind.overview, 'Overview');
  }

  String _repCount(_Prose prose) {
    final String count = prose.number('repetitions', reps.length);
    return reps.length == 1 ? '$count repetition' : '$count ${wording.plural}';
  }

  ReportSection? _range() {
    if (_inFocus.contains('range') || _inFocus.contains('smaller')) {
      return null;
    }
    final _Prose prose = _Prose();
    _describeRange(prose);
    final List<double> ratios = <double>[
      for (final RepetitionComparison rep in reps) rep.rangeRatio,
    ];
    final int low = (100 * ratios.reduce(math.min)).round();
    final int high = (100 * ratios.reduce(math.max)).round();
    if (reps.length >= 3) {
      prose.add(
        low == high
            ? 'It was the same in every repetition.'
            : 'Individual repetitions ranged from '
                '${prose.number('smallest_percent', low)}% to '
                '${prose.number('largest_percent', high)}%.',
      );
    }
    return prose.section(ReportSectionKind.range, 'Range of motion');
  }

  void _describeRange(_Prose prose) => prose.add(
        'Your ${reps.length == 1 ? '' : 'typical '}range of motion when '
        '${wording.outward} was ${prose.percent('range_percent', range)} of '
        '$referenceRange.',
      );

  ReportSection? _timing() {
    final double? out = comparison.outS;
    final double? hold = comparison.holdS;
    final double? back = comparison.backS;
    final _Prose prose = _Prose();
    if (!_inFocus.contains('pace')) {
      _describePace(prose);
    }
    if (out != null && hold != null && back != null) {
      if (!_inFocus.contains('return_pace')) {
        _describePhases(prose, out, back);
      }
      if (hold >= 0.8) {
        prose.add(
          'You held the farthest position for about '
          '${prose.number('hold_s', hold, digits: 1)} seconds.',
        );
      }
    }
    return prose.isEmpty
        ? null
        : prose.section(
            ReportSectionKind.timing,
            _inFocus.contains('pace') ? 'Pace of each phase' : 'Pace',
          );
  }

  void _describePace(_Prose prose) {
    // The bounds of a full tempo score.
    final String comparisonWord = tempo < 0.8
        ? 'faster than'
        : tempo > 1.25
            ? 'slower than'
            : 'similar to';
    prose.add(
      '${reps.length == 1 ? 'The repetition' : 'A typical repetition'} took '
      'about '
      '${prose.number('repetition_s', comparison.durationPerRepetitionS!, digits: 1)} '
      'seconds, $comparisonWord the '
      '${prose.number('reference_s', comparison.reference.tempoS, digits: 1)} '
      'seconds in $reference.',
    );
  }

  void _describePhases(_Prose prose, double out, double back) => prose.add(
        '${_capitalized(wording.outward)} took about '
        '${prose.number('out_s', out, digits: 1)} seconds, and '
        '${wording.back} took about '
        '${prose.number('back_s', back, digits: 1)} seconds.',
      );

  bool get _returnsQuickly {
    final double? out = comparison.outS;
    final double? back = comparison.backS;
    return out != null && back != null && back < 0.6 * out && back < 1;
  }

  ReportSection? _steadiness() {
    if (hesitation == null || _inFocus.contains('steadiness')) {
      return null;
    }
    final _Prose prose = _Prose();
    _describeSteadiness(prose);
    return prose.section(ReportSectionKind.steadiness, 'Smoothness');
  }

  void _describeSteadiness(_Prose prose) => prose.add(
        hesitation! <= 0.05
            ? 'Your movement was smooth, without noticeable pauses.'
            : '${reps.length == 1 ? 'Your' : 'In a typical repetition, your'} '
                'movement slowed almost to a stop or changed direction for '
                'about ${prose.percent('paused_percent', hesitation!)} of the '
                'moving time.',
      );

  ReportSection? _sides() {
    if (_inFocus.contains('sides') || _inFocus.contains('switch_sides')) {
      return null;
    }
    final _Prose prose = _Prose();
    if (_onlyOneDirection) {
      _describeOneDirection(prose);
    } else if (sides != null && (_sidesDiffer || sideRatio! >= _evenSides)) {
      _describeSides(prose);
    } else {
      return null;
    }
    return prose.section(ReportSectionKind.sides, 'Left and right sides');
  }

  void _describeOneDirection(_Prose prose) => prose.add(
        'All ${prose.number('repetitions', reps.length)} repetitions were on '
        'your ${reps.first.side} side. This exercise uses both sides in turn.',
      );

  void _describeSides(_Prose prose) {
    final (double left, double right) = sides!;
    final String leftDeg = prose.number('left_deg', left);
    final String rightDeg = prose.number('right_deg', right);
    if (sideRatio! >= _evenSides) {
      prose.add(
        'Your range of motion was similar on both sides: about $leftDeg '
        'degrees on the left and $rightDeg degrees on the right.',
      );
      return;
    }
    final bool isLeft = left < right;
    final String smaller = isLeft ? 'left' : 'right';
    final String larger = isLeft ? 'right' : 'left';
    // An exercise that goes to each side in turn has directions, not limbs.
    final String subject = wording.limb == 'side'
        ? 'In this session, your range of motion was smaller to your $smaller '
            'than to your $larger'
        : 'In this session, your $smaller ${wording.limb} moved through a smaller range than '
            'your $larger ${wording.limb}';
    prose.add(
      '$subject: about ${isLeft ? leftDeg : rightDeg} degrees compared with '
      '${isLeft ? rightDeg : leftDeg} degrees.',
    );
  }

  ReportSection? _sequence() {
    if (sequence == null || _inFocus.contains('sequence')) {
      return null;
    }
    if (!_isConsistent && !_declines && !_grows) {
      return null;
    }
    final _Prose prose = _Prose();
    _describeSequence(prose);
    return prose.section(
        ReportSectionKind.sequence, 'First to last repetition');
  }

  /// Two halves with the same average can still hold very different
  /// repetitions, so each repetition counts as well.
  bool get _isConsistent {
    final Iterable<double> ranges =
        reps.map((RepetitionComparison rep) => rep.rangeRatio);
    return sequence! >= _consistentLow &&
        sequence! <= _consistentHigh &&
        ranges.reduce(math.min) >= _evenRange * ranges.reduce(math.max);
  }

  void _describeSequence(_Prose prose) {
    if (_isConsistent) {
      prose.add(
        'Your range of motion stayed consistent from the first repetition to '
        'the last.',
      );
      return;
    }
    final String first = prose.percent('first_percent', firstRange);
    final String last = prose.percent('last_percent', lastRange);
    prose.add(
      'In this session, your range of motion '
      '${_declines ? 'decreased' : 'increased'} from an average of $first of '
      'the reference in the first ${prose.number('group_size', groupSize)} '
      'repetitions to $last in the last $groupSize.',
    );
  }

  ReportSection? _form() {
    final _Prose prose = _Prose();
    for (final FormSummary form in comparison.form) {
      if (!_inFocus.contains(form.issue.code)) {
        _describeForm(prose, form);
      }
    }
    // [comparison.form] leaves out what fewer than half of the repetitions show.
    if (reps.every((RepetitionComparison rep) => rep.form.isEmpty)) {
      final bool elbows = comparison.reference.series.keys.any(
            (String name) => name.startsWith('elbow_angle'),
          ) &&
          comparison.elbowsVisible;
      if (comparison.reference.exerciseId == 'seated_lateral_trunk_lean') {
        return null;
      }
      prose.add(
        elbows
            ? 'Your elbow position was similar to that in $reference, and your '
                'upper body did not lean noticeably to either side.'
            : 'Your upper body did not lean noticeably to either side.',
      );
    }
    return prose.isEmpty
        ? null
        : prose.section(ReportSectionKind.form, 'Body position');
  }

  void _describeForm(_Prose prose, FormSummary form) {
    final String where = form.repetitions == reps.length
        ? reps.length == 1
            ? ''
            : ' in every repetition'
        : ' in ${prose.number('${form.issue.code}_repetitions', form.repetitions)} '
            'of ${prose.number('repetitions', reps.length)} repetitions';
    switch (form.issue) {
      case FormIssue.sideLean:
        prose.add(
          'Your upper body leaned '
          '${form.side == 'both' ? 'to the side' : 'to your ${form.side}'} by '
          'about ${prose.number('side_lean_deg', form.observedDeg)} '
          'degrees$where.',
        );
      case FormIssue.bentElbow:
        prose.add(
          '${form.side == 'both' ? 'Your elbows were' : 'Your ${form.side} elbow was'} '
          'about '
          '${prose.number('elbow_difference_deg', (form.expectedDeg - form.observedDeg).abs())} '
          'degrees more bent than in $reference$where.',
        );
      case FormIssue.bentKnee:
        prose.add(
          '${form.side == 'both' ? 'Your knee' : 'Your ${form.side} knee'} '
          'bent by about ${prose.number('knee_bend_deg', form.observedDeg)} '
          'degrees as you lifted the leg$where.',
        );
    }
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
      void Function(_Prose prose) describe,
      String suggestion,
    ) {
      final _Prose prose = _Prose();
      describe(prose);
      prose.add(suggestion);
      points.add(
        ReportFocus(
          code: code,
          title: title,
          suggestion: prose._text.toString(),
          evidence: Map<String, num>.unmodifiable(prose.evidence),
        ),
      );
    }

    // Posture leads for standing exercises, where a lean affects balance.
    // For seated exercises the range of motion comes first.
    void posture() {
      if (form[FormIssue.sideLean] case final FormSummary summary) {
        add(
          'side_lean',
          'Upper body position',
          (_Prose prose) => _describeForm(prose, summary),
          wording.uprightTip,
        );
      }
    }

    void size() {
      if (range < _shortRange + 0.05 && !_isUsualRange) {
        add('range', 'Range of motion', _describeRange, wording.largerTip);
      } else if (range > _farPastRange) {
        add(
          'smaller',
          'Range of motion',
          _describeRange,
          'A smaller range is enough for this exercise.',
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
        'Left and right sides',
        _describeOneDirection,
        'Next time, try switching sides after every repetition.',
      );
    }
    if (tempo < _quickTempo) {
      add('pace', 'Pace', _describePace, wording.slowerTip);
    }
    if (_declines) {
      add(
        'sequence',
        'First to last repetition',
        _describeSequence,
        'You can pause for a rest at any time.',
      );
    }
    if (_sidesDiffer) {
      add(
        'sides',
        'Left and right sides',
        _describeSides,
        wording.limb == 'side'
            ? 'If comfortable, try a similar range on each side.'
            : 'If comfortable, try moving both ${wording.limbs} through a '
                'similar range.',
      );
    }
    if (form[FormIssue.bentElbow] case final FormSummary summary) {
      add(
        'bent_elbow',
        'Elbow position',
        (_Prose prose) => _describeForm(prose, summary),
        'If comfortable, straighten your arms slightly more as you raise '
            'them.',
      );
    }
    if (form[FormIssue.bentKnee] case final FormSummary summary) {
      add(
        'bent_knee',
        'Knee position',
        (_Prose prose) => _describeForm(prose, summary),
        'Hold your support. If comfortable, keep the lifted leg straighter, '
            'even if you lift it less.',
      );
    }
    if (tempo >= _quickTempo && _returnsQuickly) {
      add(
        'return_pace',
        'Pace of the return',
        (_Prose prose) => _describePhases(
          prose,
          comparison.outS!,
          comparison.backS!,
        ),
        'Try taking the same time for both.',
      );
    }
    if ((hesitation ?? 0) > _unsteady) {
      add(
        'steadiness',
        'Smoothness',
        _describeSteadiness,
        'Try one continuous movement at a comfortable pace.',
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
    void left(DiscardReason reason, String because, [String? plural]) {
      final int? count = counts[reason];
      if (count != null) {
        prose.add(
          '${prose.count('${reason.code}_count', count, 'movement')} '
          '${count == 1 ? 'was' : 'were'} not included because '
          '${count == 1 ? because : plural ?? because}.',
        );
      }
    }

    left(
      DiscardReason.trackingGap,
      'tracking was interrupted partway through',
    );
    left(
      DiscardReason.recordingEdge,
      'the recording started or stopped partway through',
    );
    left(DiscardReason.oneSideOnly, 'most of the movement was on one side');
    left(
      DiscardReason.tooQuick,
      'it was too fast to measure',
      'they were too fast to measure',
    );
    left(
      DiscardReason.tooSlow,
      'it took much longer than the others',
      'they took much longer than the others',
    );
    left(
      DiscardReason.differentMovement,
      'it did not match the other repetitions',
      'they did not match the other repetitions',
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
        'Your left and right sides were not compared because you were turned '
        'partly away from the camera.',
      );
    }
    if (!comparison.elbowsVisible) {
      prose.add(
        'Your elbow position was not measured because your elbows were often '
        'out of view.',
      );
    }
    prose.add(
      comparison.reference.isMeasured
          ? 'Leaning forward or backward is not measured, because it cannot be '
              'judged accurately from the front.'
          : 'The reference movement for this exercise was not measured from a '
              'person, so the comparisons are approximate.',
    );
    prose.add(_safetySentence);
    return prose.section(
      ReportSectionKind.limits,
      'What was not measured',
    );
  }

  String _confidenceReason() {
    final List<ReasonCode> reasons = comparison.reasons;
    if (reasons.contains(ReasonCode.uncertainExercise)) {
      return 'Some repetitions did not clearly follow the pattern of '
          '${wording.plural}.';
    }
    if (reasons.contains(ReasonCode.poseDiscontinuity)) {
      return 'Body tracking was interrupted during the recording, and the '
          'affected moments were not included.';
    }
    if (reasons.contains(ReasonCode.incompleteSessionTracking)) {
      return 'Part of the recording could not be tracked.';
    }
    if (reasons.contains(ReasonCode.singleRep) ||
        reasons.contains(ReasonCode.insufficientRepsForSequence)) {
      return 'There were only a few repetitions to compare, so the results are '
          'approximate.';
    }
    return 'You were clearly in view.';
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
      return 'Your upper body leaned to the side.';
    }
    if (score.rangeScore < correctionThreshold) {
      return 'Smaller range than the reference.';
    }
    if (rep.tempoRatio < _quickTempo) {
      return 'Faster than the reference.';
    }
    if (issues.contains(FormIssue.bentElbow)) {
      return 'Elbows more bent than in the reference.';
    }
    if (issues.contains(FormIssue.bentKnee)) {
      return 'The knee of the lifted leg was bent.';
    }
    if (_sidesDiffer && (rep.sideRatio ?? 1) < _clearDifference) {
      return rep.leftDeg! < rep.rightDeg!
          ? 'Smaller range on your left side.'
          : 'Smaller range on your right side.';
    }
    if ((rep.hesitation ?? 0) > _unsteady) {
      return 'The movement paused partway through.';
    }
    if (rep.rangeRatio > _largerRange) {
      return 'Larger range than the reference.';
    }
    if (rep.tempoRatio > _slowTempo) {
      return 'Slower than the reference.';
    }
    return rep.rangeRatio >= _fullRange
        ? 'Range and pace similar to the reference.'
        : rep.rangeRatio >= _shortRange
            ? 'Slightly smaller range than the reference.'
            : 'Smaller range than the reference.';
  }
}

String _capitalized(String text) =>
    '${text[0].toUpperCase()}${text.substring(1)}';
