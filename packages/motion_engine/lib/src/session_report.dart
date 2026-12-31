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
import 'filtering.dart' show median;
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

  factory ReportSection.fromJson(
    Map<String, Object?> json, {
    bool isOfFeet = false,
  }) =>
      ReportSection(
        kind: ReportSectionKind.values.byName(json['kind']! as String),
        title: _inPresentWords(json['title']! as String),
        text: _inPresentWords(
          isOfFeet
              // Earlier versions gave the tip for the legs.
              ? (json['text']! as String)
                  .replaceAll(_viewTip('legs'), _viewTip('feet'))
              : json['text']! as String,
        ),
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

/// One difference from the guide, with one practical suggestion.
final class ReportFocus {
  const ReportFocus({
    required this.code,
    required this.title,
    required this.observation,
    required this.tip,
    required this.evidence,
  });

  factory ReportFocus.fromJson(Map<String, Object?> json) {
    final String whole = _inPresentWords(json['suggestion']! as String);
    // Earlier versions stored the observation as the first sentence and no
    // separate tip.
    final String tip = json['tip'] as String? ??
        whole.substring(whole.indexOf('. ') + 1).trim();
    return ReportFocus(
      code: json['code']! as String,
      title: _inPresentWords(json['title']! as String),
      observation: whole.substring(0, whole.length - tip.length).trim(),
      tip: tip,
      evidence: _evidenceFromJson(json['evidence']),
    );
  }

  final String code;

  /// The subject, such as "Range of motion".
  final String title;

  /// What was measured.
  final String observation;

  /// What to try.
  final String tip;
  final Map<String, num> evidence;

  /// What was measured, then what to try.
  String get suggestion => '$observation $tip';

  Map<String, Object?> toJson() => <String, Object?>{
        'code': code,
        'title': title,
        'suggestion': suggestion,
        'tip': tip,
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
        note: _inPresentWords(json['note']! as String),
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

/// A repetition that counts, although the camera saw too little of it for a
/// comparison with the guide. It has no part in any average or score.
final class UncomparedRepetition {
  const UncomparedRepetition({
    required this.index,
    required this.side,
    this.part,
  });

  factory UncomparedRepetition.fromJson(Map<String, Object?> json) =>
      UncomparedRepetition(
        index: json['index']! as int,
        side: json['side']! as String,
        part: json['part'] as String?,
      );

  /// Its place among all counted repetitions, from 1.
  final int index;
  final String side;

  /// What the camera missed, such as "your left hand", or null when that is
  /// not known.
  final String? part;

  String get note =>
      "Counted. The camera couldn't see ${part ?? 'you'} clearly.";

  Map<String, Object?> toJson() => <String, Object?>{
        'index': index,
        'side': side,
        if (part != null) 'part': part,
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
    this.uncompared = const <UncomparedRepetition>[],
  });

  factory SessionReport.fromJson(Map<String, Object?> json) {
    List<Map<String, Object?>> list(String key) =>
        (json[key]! as List<Object?>).cast<Map<String, Object?>>();
    final String exerciseId = json['exercise_id']! as String;
    return SessionReport(
      exerciseId: exerciseId,
      headline: _inPresentWords(json['headline']! as String),
      overview: ReportSection.fromJson(
        json['overview']! as Map<String, Object?>,
      ),
      sections: <ReportSection>[
        for (final Map<String, Object?> section in list('sections'))
          ReportSection.fromJson(
            section,
            isOfFeet: _feetExercises.contains(exerciseId),
          ),
      ],
      focusPoints: list('focus_points').map(ReportFocus.fromJson).toList(),
      repetitions: list('repetitions').map(ReportRepetition.fromJson).toList(),
      confidence: ConfidenceLevel.values.byName(json['confidence']! as String),
      confidenceReason: _inPresentWords(json['confidence_reason']! as String),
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
      uncompared: <UncomparedRepetition>[
        if (json['uncompared'] != null)
          ...list('uncompared').map(UncomparedRepetition.fromJson),
      ],
    );
  }

  final String exerciseId;

  /// One sentence on how the session compared with the guide.
  final String headline;

  /// What the person completed.
  final ReportSection overview;

  /// Sections in reading order. A section without evidence is left out.
  final List<ReportSection> sections;

  /// At most two, or one when the evidence is only partial.
  final List<ReportFocus> focusPoints;
  final List<ReportRepetition> repetitions;

  /// Counted repetitions that are not in [repetitions]. An earlier version of
  /// the app ignores them and reads the rest of the report.
  final List<UncomparedRepetition> uncompared;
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

  /// The one thing to try next, or null.
  ///
  /// Earlier versions asked for more range without knowing whether the person
  /// stopped early or started late, so that advice is left out.
  ReportFocus? get suggestion => focusPoints.where(_isSupported).firstOrNull;

  /// The other points with advice.
  Iterable<ReportFocus> get otherSuggestions =>
      focusPoints.where(_isSupported).skip(1);

  static bool _isSupported(ReportFocus focus) =>
      focus.code != 'range' || focus.evidence.containsKey(_topKey);

  /// Whether any repetition was counted.
  bool get hasMeasurements => repetitions.isNotEmpty || uncompared.isNotEmpty;

  /// The report as continuous text, for reading aloud or sharing. It ends with
  /// [comfortSentence], which a page shows below the report.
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
        comfortSentence,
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
        if (uncompared.isNotEmpty)
          'uncompared': <Object?>[
            for (final UncomparedRepetition rep in uncompared) rep.toJson(),
          ],
      };
}

Map<String, num> _evidenceFromJson(Object? json) =>
    (json! as Map<String, Object?>).map(
      (String key, Object? value) => MapEntry<String, num>(key, value! as num),
    );

/// The exercises of the feet that a stored report can be about.
const Set<String> _feetExercises = <String>{
  'seated_heel_raise',
  'seated_toe_lift',
  'standing_heel_raise',
};

/// The words of earlier versions with the ones that replace them. The first
/// match in a text wins, so a longer phrase stands before its parts.
const List<(String, String)> _earlierWords = <(String, String)>[
  (' $comfortSentence', ''),
  ('First to last repetition', 'Consistency'),
  ('What was not measured', "What the camera couldn't measure"),
  ('Pace of each phase', 'Pace in each direction'),
  (
    'The reference movement for this exercise was not measured from a person',
    'This exercise uses an estimated guide',
  ),
  ('the range in the reference video', "the guide's range"),
  ('the reference range', "the guide's range"),
  ('% of the reference in', "% of the guide's range in"),
  ('to that in the reference video', "to the guide's"),
  ('to that in the reference movement', "to the guide's"),
  ('bent than in the reference video', "bent than the guide's"),
  ('bent than in the reference movement', "bent than the guide's"),
  ('bent than in the reference', "bent than the guide's"),
  ('range than the reference', 'range of motion than the guide'),
  ('pace similar to the reference', 'pace similar to the guide'),
  (
    "Make sure you're the only person the camera can see.",
    'If someone is helping you, ask them to stand beside you. Otherwise, try '
        'to be the only person the camera can see.',
  ),
  (
    'watch the demonstration again and check that your whole body is in view '
        'before you start.',
    'make sure your whole body is in view before you start. You can also watch '
        'the demonstration again.',
  ),
  ('Treat these results as approximate.', 'These results are approximate.'),
  ('the recording started or stopped', 'the camera started or stopped'),
  ('of the recording.', 'of the time.'),
  ('the reference video', 'the guide'),
  ('the reference movement', 'the guide'),
  ('the reference', 'the guide'),
];

/// A stored text in the words of this version, so one page never calls the same
/// thing by two names.
String _inPresentWords(String stored) => _earlierWords.fold(
      stored,
      (String text, (String, String) words) =>
          text.replaceAll(words.$1, words.$2),
    );

/// [percent] of the guide's range in words, to follow "covered".
String shareInWords(int percent) => switch (percent) {
      < 40 => "less than half of the guide's range",
      < 60 => "about half of the guide's range",
      < 70 => "about two thirds of the guide's range",
      < 80 => "about three quarters of the guide's range",
      < 90 => "most of the guide's range",
      < 110 => 'about the same range as the guide',
      < 150 => "a little more than the guide's range",
      _ => "much more than the guide's range",
    };

/// What the range of [repetitions] repetitions of [exerciseId] means, such as
/// "Your arm raises covered about half of the guide's range."
String rangeSentence(
  String exerciseId, {
  required int percent,
  required int repetitions,
}) =>
    '${_subject(exerciseId, repetitions)} covered ${shareInWords(percent)}.';

/// How the time for one repetition compares with the guide's. The limits are
/// those of a full pace score.
String paceSentence({required num seconds, required num guideSeconds}) {
  final double tempo = seconds / guideSeconds;
  return tempo < 0.8
      ? "Your pace was faster than the guide's."
      : tempo > 1.25
          ? "Your pace was slower than the guide's."
          : "Your pace was similar to the guide's.";
}

/// The remark on a repetition with only one side, in an exercise for both.
/// [side] is left or right, and [limb] is arm or leg. [sawOther] is false when
/// the camera could not see the other side.
String oneSideNote(
  String side, {
  required String limb,
  bool sawOther = true,
}) {
  final String other = side == 'left' ? 'right' : 'left';
  return 'Counted with your $side $limb. '
      '${sawOther ? 'Your $other $limb stayed close to its starting position.' : "The camera couldn't see your $other $limb well enough."}';
}

/// How far the left side moved compared with the right one, such as "Your left
/// and right arms moved about the same amount."
String sidesSentence(
  String exerciseId, {
  required num leftDeg,
  required num rightDeg,
}) {
  final ExerciseWording wording = wordingFor(exerciseId);
  final double ratio =
      math.min(leftDeg, rightDeg) / math.max(leftDeg, rightDeg);
  final (String smaller, String larger) =
      leftDeg < rightDeg ? ('left', 'right') : ('right', 'left');
  // An exercise that goes to each side in turn has directions, not limbs.
  final bool isDirection = wording.limb == 'side';
  if (ratio >= _evenSides) {
    return isDirection
        ? 'You moved about as far to the left as to the right.'
        : 'Your left and right ${wording.limbs} moved about the same amount.';
  }
  if (ratio >= _clearDifference) {
    return 'There was no clear difference between your left and right '
        '${isDirection ? 'sides' : wording.limbs}.';
  }
  if (ratio < idleSideRatio && !isDirection) {
    return 'In this session, your $larger ${wording.limb} did the movement, '
        'and your $smaller ${wording.limb} stayed close to its starting '
        'position.';
  }
  final String share = ratio < 0.4
      ? 'less than half as far'
      : ratio < 0.6
          ? 'about half as far'
          : 'about two thirds as far';
  return isDirection
      ? 'In this session, you moved $share to the $smaller as to the $larger.'
      : 'In this session, your $smaller ${wording.limb} moved $share as your '
          '$larger ${wording.limb}.';
}

String _subject(String exerciseId, int repetitions) => repetitions == 1
    ? 'Your repetition'
    : 'Your ${wordingFor(exerciseId).plural}';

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

/// Evidence of the angle at the farthest point. Advice about more range has it
/// only since the report knows whether the person stopped early or started late.
const String _topKey = 'top_deg';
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
    ? 'Motion Coach compared your movements with a video demonstration of the '
        'exercise'
    : 'Motion Coach compared your movements with an estimated guide for the '
        'exercise';

/// The body parts that a comparison can miss, with the joint that says most
/// about a movement first: the ending of the landmark name, one side, and both.
const List<(String, String, String)> _parts = <(String, String, String)>[
  ('_wrist', 'hand', 'both hands'),
  ('_ankle', 'foot', 'both feet'),
  ('_foot_index', 'foot', 'both feet'),
  ('_knee', 'knee', 'both knees'),
  ('_elbow', 'elbow', 'both elbows'),
  ('_hip', 'hips', 'your hips'),
  ('_shoulder', 'shoulders', 'your shoulders'),
];

/// What the camera missed of [hidden], such as "your left hand". Null when it
/// lost every landmark in [needed], which means the whole person.
String? _missedPart(List<String> hidden, {required List<String> needed}) {
  if (hidden.length >= needed.length) return null;
  for (final (String ending, String one, String both) in _parts) {
    final bool left = hidden.contains('left$ending');
    final bool right = hidden.contains('right$ending');
    if (left && right || (left || right) && one.endsWith('s')) return both;
    if (left || right) return 'your ${left ? 'left' : 'right'} $one';
  }
  return null;
}

List<UncomparedRepetition> _uncompared(MovementComparison comparison) {
  final List<String> needed =
      exerciseSpecById(comparison.reference.exerciseId).requiredLandmarks;
  return <UncomparedRepetition>[
    for (final UnseenRepetition rep in comparison.unseen)
      UncomparedRepetition(
        index: rep.index,
        side: rep.side,
        part: _missedPart(rep.hiddenLandmarks, needed: needed),
      ),
  ];
}

/// How to let the camera see an exercise of [limbs]. For the feet, the phone is
/// near the floor.
String _viewTip(String limbs) => switch (limbs) {
      'feet' =>
        'Keep your knees and both feet in view the whole time. It may help to '
            'keep the phone low, near the floor, and to have light in front of '
            'you.',
      _ =>
        'Keep your ${limbs == 'arms' ? 'shoulders, hands, and hips' : 'hips, knees, and feet'} '
            'in view the whole time. It may help to move the phone farther '
            'away, set it at about chest height, and have light in front of '
            'you.',
    };

/// Report for a session that supports no measurements. It explains what
/// happened and how to fix it, and it contains no numbers.
SessionReport _unmeasuredReport(MovementComparison comparison) {
  final ExerciseWording wording = wordingFor(comparison.reference.exerciseId);
  final _Prose overview = _Prose();
  final _Prose limits = _Prose();
  final String viewTip = _viewTip(wording.limbs);
  final String headline;
  final String confidenceReason;
  if (comparison.unseen.isNotEmpty) {
    headline = "Motion Coach couldn't compare your repetitions";
    confidenceReason = "The camera couldn't see your repetitions well enough "
        'to compare them with the guide.';
    overview.add(confidenceReason);
    limits.add(viewTip);
  } else if (comparison.confidence == ConfidenceLevel.insufficient) {
    headline = "Motion Coach couldn't measure this exercise";
    confidenceReason = "The camera couldn't see your movements clearly.";
    overview.add("The camera couldn't see your ${wording.plural} clearly.");
    if (comparison.reasons.contains(ReasonCode.lowSamplingRate)) {
      limits.add(
        "Your phone couldn't process the video fast enough. Wait a few "
        'minutes, then try again.',
      );
    }
    if (comparison.reasons.contains(ReasonCode.noFrames) ||
        comparison.reasons.contains(ReasonCode.lowRequiredLandmarkCoverage)) {
      limits.add(viewTip);
    }
    if (comparison.reasons.contains(ReasonCode.poseDiscontinuity)) {
      limits.add(
        'Motion Coach lost track of you, which can happen when someone else '
        'is in view. If someone is helping you, ask them to stand beside you. '
        'Otherwise, try to be the only person the camera can see.',
      );
    }
  } else if (comparison.match == ExerciseMatch.different) {
    final String? likely = comparison.likelyExerciseId;
    headline = 'This looked like a different exercise';
    confidenceReason = "Your movements didn't look like ${wording.plural}.";
    overview.add("These movements didn't look like ${wording.plural}.");
    if (likely != null) {
      overview.add('They looked more like ${wordingFor(likely).plural}.');
    }
    limits.add(
      'If you were doing ${wording.plural}, make sure your whole body is in '
      'view before you start. You can also watch the demonstration again.',
    );
  } else {
    final Set<DiscardReason> seen = <DiscardReason>{
      for (final DiscardedMovement movement in comparison.discarded)
        movement.reason,
    };
    headline = "Motion Coach couldn't count any completed repetitions";
    confidenceReason = "The camera could see you, but Motion Coach couldn't "
        'identify a completed repetition.';
    if (seen.contains(DiscardReason.tooQuick)) {
      overview.add(
        'The camera could see you, but the movements were too fast to count '
        'reliably.',
      );
      limits.add(wording.slowerTip);
    } else if (seen.contains(DiscardReason.tooSmall)) {
      overview.add(
        'The camera could see you, but the movements were too small to count '
        'reliably.',
      );
      limits.add(wording.largerTip);
    } else if (seen.contains(DiscardReason.trackingGap)) {
      overview.add(
        'The camera lost sight of you before the movement was finished.',
      );
      limits.add(viewTip);
    } else {
      overview.add(
        'The camera could see you, but none of the movements looked like a '
        'complete repetition.',
      );
      limits.add(
        'Follow the demonstration from the starting position to the end of '
        'the movement and back.',
      );
    }
  }
  return SessionReport(
    exerciseId: comparison.reference.exerciseId,
    headline: headline,
    overview: overview.section(ReportSectionKind.overview, 'Overview'),
    sections: <ReportSection>[
      if (!limits.isEmpty)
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
    uncompared: _uncompared(comparison),
  );
}

/// Belongs on every page with results or advice about a movement.
const String comfortSentence = 'Move within a comfortable range, and stop if '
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

  /// Whether one side did the typical repetition alone in an exercise for both.
  /// The range is then a mean of both sides, so it cannot show whether the side
  /// that moved should go farther.
  bool get _isOneSided =>
      2 *
          reps
              .where((RepetitionComparison rep) => _onlySide(rep) != null)
              .length >=
      reps.length;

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
      uncompared: _uncompared(comparison),
    );
  }

  String _headline() {
    if (comparison.match == ExerciseMatch.unsure) {
      return 'Some repetitions may have been a different exercise.';
    }
    final String subject =
        _subject(comparison.reference.exerciseId, reps.length);
    return switch (comparison.score!) {
      >= 88 => '$subject closely matched the guide.',
      >= 75 => '$subject came close to the guide.',
      >= 50 => '$subject partly matched the guide.',
      _ => '$subject differed from the guide.',
    };
  }

  ReportSection _overview() {
    final _Prose prose = _Prose();
    prose.add(
      'You completed ${_repCount(prose)} in '
      '${prose.count('duration_s', comparison.durationS.round(), 'second')}.',
    );
    if (comparison.match == ExerciseMatch.unsure) {
      prose.add('These results are approximate.');
    }
    return prose.section(ReportSectionKind.overview, 'Overview');
  }

  String _repCount(_Prose prose) {
    final int counted = comparison.countedRepetitions;
    final String count = prose.number('repetitions', counted);
    return counted == 1 ? '$count repetition' : '$count ${wording.plural}';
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
            : 'Your repetitions ranged from '
                '${prose.number('smallest_percent', low)}% to '
                '${prose.number('largest_percent', high)}%.',
      );
    }
    return prose.section(ReportSectionKind.range, 'Range of motion');
  }

  /// The percentage is only in the evidence, because the page shows it as a
  /// value beside the sentence.
  void _describeRange(_Prose prose) {
    prose.percent('range_percent', range);
    prose.add(
      rangeSentence(
        comparison.reference.exerciseId,
        percent: prose.evidence['range_percent']!.toInt(),
        repetitions: reps.length,
      ),
    );
  }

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
            _inFocus.contains('pace') ? 'Pace in each direction' : 'Pace',
          );
  }

  void _describePace(_Prose prose) {
    final String seconds = prose.number(
      'repetition_s',
      comparison.durationPerRepetitionS!,
      digits: 1,
    );
    final String guide = prose.number(
      'reference_s',
      comparison.reference.tempoS,
      digits: 1,
    );
    prose
      ..add(
        paceSentence(
          seconds: comparison.durationPerRepetitionS!,
          guideSeconds: comparison.reference.tempoS,
        ),
      )
      ..add(
        'Your ${reps.length == 1 ? '' : 'typical '}repetition took about '
        "$seconds seconds. The guide's took $guide seconds.",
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
            : '${reps.length == 1 ? 'You' : 'In a typical repetition, you'} '
                'nearly stopped or changed direction for about '
                '${prose.percent('paused_percent', hesitation!)} of the '
                'movement.',
      );

  ReportSection? _sides() {
    if (_inFocus.contains('sides') || _inFocus.contains('switch_sides')) {
      return null;
    }
    final _Prose prose = _Prose();
    if (_onlyOneDirection) {
      _describeOneDirection(prose);
    } else if (sides != null &&
        (_canCompareWithin || sideRatio! >= _evenSides)) {
      _describeSides(prose);
    } else {
      return null;
    }
    return prose.section(ReportSectionKind.sides, 'Left and right sides');
  }

  void _describeOneDirection(_Prose prose) => prose.add(
        'All ${prose.number('repetitions', reps.length)} repetitions were on '
        'your ${reps.first.side} side. This exercise alternates between both '
        'sides.',
      );

  /// The degrees are only in the evidence, because a comparison of the sides
  /// says more than two angles.
  void _describeSides(_Prose prose) {
    final (double left, double right) = sides!;
    prose
      ..number('left_deg', left)
      ..number('right_deg', right)
      ..add(
        sidesSentence(
          comparison.reference.exerciseId,
          leftDeg: left,
          rightDeg: right,
        ),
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
    return prose.section(ReportSectionKind.sequence, 'Consistency');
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
        'Your range of motion stayed about the same throughout.',
      );
      return;
    }
    final String first = prose.percent('first_percent', firstRange);
    final String last = prose.percent('last_percent', lastRange);
    prose
      ..add(
        'Your range of motion got ${_declines ? 'smaller' : 'larger'} toward '
        'the end.',
      )
      ..add(
        "It went from an average of $first of the guide's range in the first "
        '${prose.number('group_size', groupSize)} repetitions to $last in the '
        'last $groupSize.',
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
            ? "Your elbows were in a similar position to the guide's, and you "
                "didn't lean noticeably to either side."
            : "You didn't lean noticeably to either side.",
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
          'You leaned '
          '${form.side == 'both' ? 'to the side' : 'to your ${form.side}'} by '
          'about ${prose.number('side_lean_deg', form.observedDeg)} '
          'degrees$where.',
        );
      case FormIssue.bentElbow:
        prose.add(
          '${form.side == 'both' ? 'Your elbows were' : 'Your ${form.side} elbow was'} '
          'about '
          '${prose.number('elbow_difference_deg', (form.expectedDeg - form.observedDeg).abs())} '
          "degrees more bent than the guide's$where.",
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
      String tip,
    ) {
      final _Prose prose = _Prose();
      describe(prose);
      points.add(
        ReportFocus(
          code: code,
          title: title,
          observation: prose._text.toString(),
          tip: tip,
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

    // Where the typical repetition started and turned, and where the guide does.
    void limits(_Prose prose) {
      double typical(double Function(RepetitionComparison) angle) => median(
          <double>[for (final RepetitionComparison rep in reps) angle(rep)]);
      prose
        ..number('rest_deg', typical((RepetitionComparison rep) => rep.restDeg))
        ..number(_topKey, typical((RepetitionComparison rep) => rep.topDeg))
        ..number('guide_rest_deg', comparison.reference.restDeg)
        ..number('guide_top_deg', comparison.reference.topDeg);
    }

    void size() {
      if (range < _shortRange + 0.05 && !_isUsualRange && !_isOneSided) {
        if (comparison.reachesReferenceTop) {
          final int lateStarts = reps
              .where((RepetitionComparison rep) =>
                  rep.rangeRatio < _shortRange + 0.05 &&
                  comparison.reference.isReachedBy(rep.topDeg))
              .length;
          if (2 * lateStarts <= reps.length) return;
          add(
            'start_position',
            'Starting position',
            (_Prose prose) {
              prose.add(
                'You reached about the same point as the guide. The range is '
                'smaller because you started '
                '${lateStarts == reps.length ? 'each repetition' : 'most repetitions'} '
                'partway through the movement.',
              );
              limits(prose);
            },
            'If it feels comfortable, return all the way to the starting '
                'position after each repetition.',
          );
        } else {
          add(
            'range',
            'Range of motion',
            (_Prose prose) {
              _describeRange(prose);
              limits(prose);
            },
            wording.largerTip,
          );
        }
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
        'Consistency',
        _describeSequence,
        'You can pause to rest at any time.',
      );
    }
    if (_sidesDiffer) {
      add(
        'sides',
        'Left and right sides',
        _describeSides,
        wording.limb == 'side'
            ? 'If it feels comfortable, try a similar range on each side.'
            : 'If it feels comfortable, try moving both ${wording.limbs} '
                'about the same amount.',
      );
    }
    if (form[FormIssue.bentElbow] case final FormSummary summary) {
      add(
        'bent_elbow',
        'Elbow position',
        (_Prose prose) => _describeForm(prose, summary),
        'If it feels comfortable, straighten your arms a little more as you '
            'raise them.',
      );
    }
    if (form[FormIssue.bentKnee] case final FormSummary summary) {
      add(
        'bent_knee',
        'Knee position',
        (_Prose prose) => _describeForm(prose, summary),
        'Hold your support. If it feels comfortable, keep the lifted leg '
            'straighter, even if you lift it less.',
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
        'Try taking about the same time in both directions.',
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
      'Motion Coach lost track of you partway through',
    );
    left(
      DiscardReason.recordingEdge,
      'the camera started or stopped partway through',
    );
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
        'The camera could see you clearly for '
        '${prose.percent('coverage_percent', comparison.coverage)} of the '
        'time.',
      );
    }
    if (!comparison.sidesComparable &&
        comparison.laterality != ExerciseLaterality.none) {
      prose.add(
        "Motion Coach couldn't compare your left and right sides because you "
        'were turned partly away from the camera.',
      );
    }
    if (!comparison.elbowsVisible) {
      prose.add(
        "Motion Coach couldn't measure your elbow position because your "
        'elbows were often out of view.',
      );
    }
    prose.add(
      comparison.reference.isMeasured
          ? "From the front, the camera can't judge how far you lean forward "
              'or backward.'
          : 'This exercise uses an estimated guide, so the comparisons are '
              'approximate.',
    );
    return prose.section(
      ReportSectionKind.limits,
      "What the camera couldn't measure",
    );
  }

  String _confidenceReason() {
    final List<ReasonCode> reasons = comparison.reasons;
    if (reasons.contains(ReasonCode.uncertainExercise)) {
      return "Some repetitions didn't look clearly like ${wording.plural}.";
    }
    if (reasons.contains(ReasonCode.poseDiscontinuity)) {
      return 'Motion Coach lost track of you at times and left those moments '
          'out.';
    }
    if (reasons.contains(ReasonCode.incompleteSessionTracking)) {
      return "Motion Coach couldn't follow all of your movements.";
    }
    if (reasons.contains(ReasonCode.singleRep) ||
        reasons.contains(ReasonCode.insufficientRepsForSequence)) {
      return 'This report is based on '
          '${reps.length == 1 ? 'one repetition' : '${reps.length} repetitions'}, '
          'so the comparison is limited.';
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
      side: _onlySide(rep) ?? rep.side,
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

  /// The side that did the movement alone in an exercise for both, or null.
  String? _onlySide(RepetitionComparison rep) {
    if (comparison.laterality != ExerciseLaterality.bilateralSync) return null;
    return switch ((rep.leftDeg, rep.rightDeg)) {
      (null, null) => null,
      (_, null) => 'left',
      (null, _) => 'right',
      (final double left, final double right) =>
        math.min(left, right) >= idleSideRatio * math.max(left, right)
            ? null
            : left > right
                ? 'left'
                : 'right',
    };
  }

  /// The most useful short remark about one repetition.
  String _note(RepetitionComparison rep) {
    if (_onlySide(rep) case final String side) {
      return oneSideNote(
        side,
        limb: wording.limb,
        sawOther: rep.leftDeg != null && rep.rightDeg != null,
      );
    }
    final Set<FormIssue> issues = <FormIssue>{
      for (final FormObservation observation in rep.form) observation.issue,
    };
    final ExerciseRepScore score = rep.score;
    if (issues.contains(FormIssue.sideLean)) {
      return 'You leaned to the side.';
    }
    if (score.rangeScore < correctionThreshold) {
      return 'Smaller range of motion than the guide.';
    }
    if (rep.tempoRatio < _quickTempo) {
      return 'Faster than the guide.';
    }
    if (issues.contains(FormIssue.bentElbow)) {
      return "Elbows more bent than the guide's.";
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
      return 'Larger range of motion than the guide.';
    }
    if (rep.tempoRatio > _slowTempo) {
      return 'Slower than the guide.';
    }
    return rep.rangeRatio >= _fullRange
        ? 'Similar range and pace to the guide.'
        : rep.rangeRatio >= _shortRange
            ? 'Slightly smaller range of motion than the guide.'
            : 'Smaller range of motion than the guide.';
  }
}

String _capitalized(String text) =>
    '${text[0].toUpperCase()}${text.substring(1)}';
