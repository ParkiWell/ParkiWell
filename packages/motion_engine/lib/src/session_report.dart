/// The report about a session: what it holds, and how it is stored.
///
/// [SessionReport.fromJson] also reads reports of earlier versions and puts
/// their texts into the words of this one. `session_report_builder.dart` writes
/// a new report.
library;

import 'confidence.dart';
import 'exercise_specs.dart';
import 'exercise_wording.dart';
import 'movement_pattern.dart';
import 'reference_motion.dart';
import 'scoring.dart';

/// Belongs on every page with results or advice about a movement.
const String comfortSentence = 'Move within a comfortable range, and stop if '
    'you feel pain, dizziness, or shortness of breath.';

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

  /// Reads a section of a report on [exerciseId].
  factory ReportSection.fromJson(
    Map<String, Object?> json, {
    required String exerciseId,
  }) =>
      ReportSection(
        kind: ReportSectionKind.values.byName(json['kind']! as String),
        title: _inPresentWords(json['title']! as String),
        text: _inPresentWords(
          // A newer version can have stored an exercise that this one lacks.
          exerciseRegistry.containsKey(exerciseId)
              ? (json['text']! as String)
                  .replaceAll(_anyCameraTip, cameraTipFor(exerciseId))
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

  /// Evidence of the angle at the farthest point. Advice about more range has it
  /// only since the report knows whether the person stopped early or started
  /// late.
  static const String topKey = 'top_deg';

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

  String get note => "This repetition was counted, but the camera couldn't see "
      "${part ?? 'you'} clearly enough to measure it.";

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
        exerciseId: exerciseId,
      ),
      sections: <ReportSection>[
        for (final Map<String, Object?> section in list('sections'))
          ReportSection.fromJson(
            section,
            exerciseId: exerciseId,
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
  String get provenanceLabel => switch (provenance) {
        ReferenceProvenance.measuredFootage =>
          'Motion Coach compared your movements with a video demonstration of '
              'the exercise',
        ReferenceProvenance.draftModel =>
          'Motion Coach compared your movements with the demonstration of this '
              'exercise',
      };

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
      focus.code != 'range' || focus.evidence.containsKey(ReportFocus.topKey);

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

/// The camera tip of every version. Earlier ones named other parts of the body.
final RegExp _anyCameraTip = RegExp(
  r'Keep your [^.]+ in view the whole time\. It may help to [^.]+\.',
);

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
  // Everything above ends in the words of the version that said "guide".
  (
    'This exercise uses an estimated guide, so the comparisons are',
    'The angles and timing in this demonstration are estimates, so the '
        'comparisons are',
  ),
  ('compare them with the guide.', 'measure them.'),
  ("% of the guide's range in", '% of the demonstrated range in'),
  ("the guide's range", 'the range in the demonstration'),
  ("bent than the guide's", 'bent than in the demonstration'),
  ("similar to the guide's", 'similar to the demonstration'),
  ("faster than the guide's", 'faster than the demonstration'),
  ("slower than the guide's", 'slower than the demonstration'),
  ("position to the guide's", 'position to the demonstration'),
  ("The guide's took", 'The demonstration took'),
  ('range of motion than the guide', 'range than in the demonstration'),
  ('the guide', 'the demonstration'),
  // The demonstration of some exercises was not measured from a person.
  ('the person in the demonstration', 'in the demonstration'),
];

/// A stored text in the words of this version, so one page never calls the same
/// thing by two names.
String _inPresentWords(String stored) => _earlierWords.fold(
      stored,
      (String text, (String, String) words) =>
          text.replaceAll(words.$1, words.$2),
    );
