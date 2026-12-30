import 'package:motion_engine/motion_engine.dart'
    show
        SessionReport,
        combineScores,
        focusTexts,
        movementMatchScore,
        reasonLowCoverage;
import 'package:uuid/uuid.dart';

import '../services/app_logger.dart';
import 'motion_exercise_catalog.dart';

/// How a planned exercise ended. Whether the camera could measure it is
/// separate, in [MotionSessionStep.assessed].
enum MotionStepStatus {
  completed('completed'),
  endedEarly('ended_early'),
  timeLimit('time_limit'),
  skipped('skipped'),
  notStarted('not_started');

  const MotionStepStatus(this.code);

  final String code;

  static MotionStepStatus? fromCode(Object? code) {
    for (final MotionStepStatus status in values) {
      if (status.code == code) return status;
    }
    return null;
  }
}

class MotionSessionRecord {
  const MotionSessionRecord({
    required this.id,
    required this.completedAt,
    required this.routineId,
    required this.routineName,
    required this.engineVersion,
    required this.overallScore,
    required this.assessedSteps,
    required this.totalSteps,
    required this.strengths,
    required this.focusAreas,
    required this.steps,
    this.endedEarly = false,
    this.isDateKnown = true,
    this.report,
  });

  factory MotionSessionRecord.fromEvaluation(
    Map<String, Object?> evaluation, {
    required DateTime completedAt,
    String? id,
    bool endedEarly = false,
  }) {
    if (evaluation['schema_version'] != 'session-evaluation.v1') {
      throw const FormatException('unsupported evaluation schema');
    }
    final Map<String, Object?> routine =
        evaluation['routine']! as Map<String, Object?>;
    final Map<String, Object?> overall =
        evaluation['overall']! as Map<String, Object?>;
    final Map<String, Object?> summary =
        evaluation['summary']! as Map<String, Object?>;
    final List<MotionSessionStep> steps =
        (evaluation['steps']! as List<Object?>)
            .map(
              (Object? value) => MotionSessionStep.fromEvaluation(
                value! as Map<String, Object?>,
              ),
            )
            .toList(growable: false);
    return MotionSessionRecord(
      id: id ?? const Uuid().v4(),
      completedAt: completedAt,
      routineId: routine['routine_id']! as String,
      routineName: routine['display_name']! as String,
      engineVersion: evaluation['engine_version']! as String,
      overallScore: _sessionScore(
        steps,
        (overall['score'] as num?)?.toDouble(),
      ),
      endedEarly: endedEarly,
      assessedSteps: steps.where((step) => step.assessed).length,
      totalSteps: (overall['total_steps']! as num).toInt(),
      strengths: List<String>.from(summary['strengths']! as List<Object?>),
      focusAreas: List<String>.from(summary['focus_areas']! as List<Object?>),
      steps: steps,
    );
  }

  /// A single exercise.
  ///
  /// [repetitions] are the measured ones. [completedRepetitions] is what the
  /// person did, as the live session counted it, and defaults to them.
  factory MotionSessionRecord.fromMotionCheck({
    required String exerciseId,
    required String exerciseTitle,
    required DateTime completedAt,
    required bool assessed,
    required double coverage,
    required int targetRepetitions,
    required List<MotionSessionRep> repetitions,
    required String engineVersion,
    int? completedRepetitions,
    MotionStepStatus? status,
    List<String> reasonCodes = const <String>[],
    bool isDateKnown = true,
    SessionReport? report,
    String? id,
  }) {
    final double? score = _repetitionScore(exerciseId, repetitions);
    return MotionSessionRecord(
      id: id ?? const Uuid().v4(),
      completedAt: completedAt,
      routineId: '$_singlePrefix$exerciseId',
      routineName: exerciseTitle,
      engineVersion: engineVersion,
      overallScore: score,
      endedEarly: status == MotionStepStatus.endedEarly,
      isDateKnown: isDateKnown,
      assessedSteps: assessed ? 1 : 0,
      totalSteps: 1,
      strengths: const <String>[],
      focusAreas: const <String>[],
      report: report,
      steps: <MotionSessionStep>[
        MotionSessionStep(
          exerciseId: exerciseId,
          assessed: assessed,
          coverage: coverage,
          completedRepetitions: completedRepetitions ?? repetitions.length,
          targetRepetitions: targetRepetitions,
          status: status,
          overallScore: score,
          rangeScore: null,
          tempoScore: null,
          smoothnessScore: null,
          symmetryScore: null,
          repetitions: repetitions,
          reasonCodes: reasonCodes,
        ),
      ],
    );
  }

  /// Reads a stored record. Its scores are computed again from the repetitions,
  /// because earlier versions multiplied the score of a routine exercise by the
  /// share of repetitions that were done.
  factory MotionSessionRecord.fromJson(Map<String, Object?> json) {
    final List<MotionSessionStep> steps = (json['steps']! as List<Object?>)
        .map(
          (Object? value) =>
              MotionSessionStep.fromJson(value! as Map<String, Object?>),
        )
        .toList(growable: false);
    return MotionSessionRecord(
      id: json['id'] as String? ?? const Uuid().v4(),
      completedAt: DateTime.parse(json['completed_at']! as String).toLocal(),
      routineId: json['routine_id']! as String,
      routineName: json['routine_name']! as String,
      engineVersion: json['engine_version']! as String,
      overallScore: _sessionScore(
        steps,
        (json['overall_score'] as num?)?.toDouble(),
      ),
      endedEarly: json['ended_early'] == true,
      isDateKnown: json['date_unknown'] != true,
      assessedSteps: steps.where((step) => step.assessed).length,
      totalSteps: (json['total_steps']! as num).toInt(),
      strengths: List<String>.from(json['strengths']! as List<Object?>),
      focusAreas: List<String>.from(json['focus_areas']! as List<Object?>),
      steps: steps,
      report: _reportFromJson(json['report']),
    );
  }

  static const String _singlePrefix = 'check:';

  /// Records written before reports were stored have none, and a report from
  /// a newer engine must not cost the person the rest of the record.
  static SessionReport? _reportFromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    try {
      return SessionReport.fromJson(json);
    } on Object catch (error, stackTrace) {
      AppLogger().warning(
        'A stored report could not be read',
        error,
        stackTrace,
      );
      return null;
    }
  }

  /// Stable identity for cloud sync and restore dedupe.
  final String id;

  /// When the session ended, or when its video was added if [isDateKnown] is
  /// false.
  final DateTime completedAt;

  /// False for a video from the library, which can show an earlier day.
  final bool isDateKnown;
  final String routineId;
  final String routineName;
  final String engineVersion;
  final double? overallScore;
  final bool endedEarly;
  final int assessedSteps;
  final int totalSteps;
  final List<String> strengths;
  final List<String> focusAreas;
  final List<MotionSessionStep> steps;

  /// The written feedback for a single recorded exercise. It exists only on
  /// the device that produced it.
  final SessionReport? report;

  /// False for a session of which only the repetitions are known.
  bool get isMeasured => assessedSteps > 0;

  int get completedRepetitions => steps.fold<int>(
    0,
    (int total, MotionSessionStep step) => total + step.completedRepetitions,
  );

  int repetitionsOf(String exerciseId) => steps.fold<int>(
    0,
    (int total, MotionSessionStep step) => step.exerciseId == exerciseId
        ? total + step.completedRepetitions
        : total,
  );

  /// Whether this is one exercise that was started on its own.
  bool get isSingleExercise => routineId.startsWith(_singlePrefix);

  /// How [step] ended, or null when an earlier version stored too little to
  /// tell.
  MotionStepStatus? statusOf(MotionSessionStep step) =>
      step.status ??
      (step.completedRepetitions >= step.targetRepetitions
          ? MotionStepStatus.completed
          : endedEarly && identical(step, steps.last)
          ? MotionStepStatus.endedEarly
          : null);

  /// The number of planned exercises, or null for a routine that an earlier
  /// version ended early. It stored only the exercises that were reached.
  int? get plannedSteps =>
      endedEarly && steps.any((step) => step.status == null)
      ? null
      : totalSteps;

  /// What to try next time. Advice about the camera is kept only when the
  /// person was out of view. Earlier versions also gave it for a skipped
  /// exercise.
  List<String> get suggestions => <String>[
    for (final String line in focusAreas)
      if (focusTexts.containsValue(line) ||
          steps.any((step) => step.reasonCodes.contains(reasonLowCoverage)))
        line,
  ];

  /// The record as this device stores it, with the written report.
  Map<String, Object?> toLocalJson() => <String, Object?>{
    ..._json(isBackup: false),
    if (report case final SessionReport report) 'report': report.toJson(),
  };

  /// The record as account backup sends it. The written report is left out,
  /// because the backup disclosure covers only scores and repetition data.
  Map<String, Object?> toJson() => _json(isBackup: true);

  Map<String, Object?> _json({required bool isBackup}) => <String, Object?>{
    'id': id,
    'completed_at': completedAt.toUtc().toIso8601String(),
    'routine_id': routineId,
    'routine_name': routineName,
    'engine_version': engineVersion,
    'overall_score': overallScore,
    if (endedEarly) 'ended_early': true,
    if (!isDateKnown) 'date_unknown': true,
    'assessed_steps': assessedSteps,
    'total_steps': totalSteps,
    'strengths': strengths,
    'focus_areas': focusAreas,
    'steps': <Object?>[
      for (final MotionSessionStep step in steps)
        step.toJson(isBackup: isBackup),
    ],
  };
}

/// The match score of measured [repetitions], or null when they give none.
double? _repetitionScore(
  String exerciseId,
  List<MotionSessionRep> repetitions,
) {
  final List<double> scores = <double>[
    for (final MotionSessionRep rep in repetitions)
      if (rep.overallScore case final double score) score,
  ];
  return scores.length < repetitions.length
      ? null
      : movementMatchScore(
          scores,
          isMeasured: hasMeasuredReference(exerciseId),
        );
}

/// The match score of a whole session, from every measured repetition in it.
///
/// [stored] stands for a session of exercises that this version does not know.
double? _sessionScore(List<MotionSessionStep> steps, double? stored) {
  if (!steps.any((step) => _isKnown(step.exerciseId))) return stored;
  return movementMatchScore(<double>[
    for (final MotionSessionStep step in steps)
      if (step.assessed && hasMeasuredReference(step.exerciseId))
        if (step.repetitions.isEmpty)
          // Records from before the repetitions were stored.
          for (int rep = 0; rep < step.completedRepetitions; rep += 1)
            ?step.overallScore
        else
          for (final MotionSessionRep rep in step.repetitions)
            ?rep.overallScore,
  ], isMeasured: true);
}

bool _isKnown(String exerciseId) => findMotionExercise(exerciseId) != null;

class MotionSessionStep {
  const MotionSessionStep({
    required this.exerciseId,
    required this.assessed,
    this.coverage,
    required this.completedRepetitions,
    required this.targetRepetitions,
    this.status,
    required this.overallScore,
    required this.rangeScore,
    required this.tempoScore,
    required this.smoothnessScore,
    required this.symmetryScore,
    this.repetitions = const <MotionSessionRep>[],
    this.reasonCodes = const <String>[],
    this.cueCounts = const <String, int>{},
  });

  factory MotionSessionStep.fromEvaluation(Map<String, Object?> step) {
    final Map<String, Object?>? score = step['score'] as Map<String, Object?>?;
    return MotionSessionStep._read(
      step,
      repetitions: <MotionSessionRep>[
        for (final Object? value
            in step['repetitions'] as List<Object?>? ?? const <Object?>[])
          MotionSessionRep.fromEvaluation(value! as Map<String, Object?>),
      ],
      overall: score?['overall'],
      range: score?['range'],
      tempo: score?['tempo'],
      smoothness: score?['smoothness'],
      symmetry: score?['symmetry'],
      cueCounts: <String, int>{
        for (final Object? cue
            in step['cues'] as List<Object?>? ?? const <Object?>[])
          if (cue is Map<String, Object?> && cue['code'] is String)
            cue['code']! as String: (cue['count'] as num?)?.toInt() ?? 0,
      },
    );
  }

  factory MotionSessionStep.fromJson(Map<String, Object?> json) =>
      MotionSessionStep._read(
        json,
        // Absent in records written before per-rep evidence was stored.
        repetitions: <MotionSessionRep>[
          for (final Object? value
              in json['repetitions'] as List<Object?>? ?? const <Object?>[])
            MotionSessionRep.fromJson(value! as Map<String, Object?>),
        ],
        overall: json['overall_score'],
        range: json['range_score'],
        tempo: json['tempo_score'],
        smoothness: json['smoothness_score'],
        symmetry: json['symmetry_score'],
        cueCounts: <String, int>{
          for (final MapEntry<String, Object?> entry
              in (json['cue_counts'] as Map<String, Object?>? ??
                      const <String, Object?>{})
                  .entries)
            entry.key: (entry.value as num?)?.toInt() ?? 0,
        },
      );

  /// The parts that an evaluation and a stored record write the same way.
  factory MotionSessionStep._read(
    Map<String, Object?> json, {
    required List<MotionSessionRep> repetitions,
    required Object? overall,
    required Object? range,
    required Object? tempo,
    required Object? smoothness,
    required Object? symmetry,
    required Map<String, int> cueCounts,
  }) {
    double? number(Object? value) => (value as num?)?.toDouble();
    final String exerciseId = json['exercise_id']! as String;
    final int completed = (json['completed_repetitions']! as num).toInt();
    final int target = (json['target_repetitions']! as num).toInt();
    return MotionSessionStep(
      exerciseId: exerciseId,
      // Earlier versions refused the repetitions of an exercise when the
      // person was out of view around them.
      assessed: json['assessed']! as bool || repetitions.isNotEmpty,
      coverage: number(json['coverage']),
      completedRepetitions: completed,
      targetRepetitions: target,
      status: MotionStepStatus.fromCode(json['status']),
      overallScore: !_isKnown(exerciseId)
          ? number(overall)
          : repetitions.isNotEmpty
          ? _repetitionScore(exerciseId, repetitions)
          : _scoreWithoutRepetitions(
              exerciseId,
              completed: completed,
              isShort: completed < target,
              overall: number(overall),
              range: number(range),
              tempo: number(tempo),
              smoothness: number(smoothness),
              symmetry: number(symmetry),
            ),
      rangeScore: number(range),
      tempoScore: number(tempo),
      smoothnessScore: number(smoothness),
      symmetryScore: number(symmetry),
      repetitions: List<MotionSessionRep>.unmodifiable(repetitions),
      reasonCodes: List<String>.from(
        json['reason_codes'] as List<Object?>? ?? const <Object?>[],
      ),
      cueCounts: cueCounts,
    );
  }

  /// The score of a record from before the repetitions were stored. One with
  /// fewer repetitions than planned was marked down for them, so its score
  /// comes from its parts, which were not.
  static double? _scoreWithoutRepetitions(
    String exerciseId, {
    required int completed,
    required bool isShort,
    required double? overall,
    required double? range,
    required double? tempo,
    required double? smoothness,
    required double? symmetry,
  }) {
    if (overall == null) return null;
    final double? score = !isShort
        ? overall
        : range == null || tempo == null || smoothness == null
        ? null
        : combineScores(range, tempo, smoothness, symmetry);
    return score == null
        ? null
        : movementMatchScore(
            List<double>.filled(completed, score),
            isMeasured: hasMeasuredReference(exerciseId),
          );
  }

  final String exerciseId;
  final bool assessed;

  /// Fraction of camera frames the engine could measure for this step, or
  /// null for records stored before coverage was kept.
  final double? coverage;

  /// What the person did. [repetitions] can hold fewer, when the camera could
  /// not measure all of them.
  final int completedRepetitions;
  final int targetRepetitions;

  /// Null in records from before it was stored. [MotionSessionRecord.statusOf]
  /// also covers those.
  final MotionStepStatus? status;

  /// The movement match score, or null when the repetitions give none.
  final double? overallScore;
  final double? rangeScore;
  final double? tempoScore;
  final double? smoothnessScore;
  final double? symmetryScore;

  /// Per-repetition engine evidence, oldest first. This is what makes the
  /// post-session report evidence-based rather than a bare score: observed
  /// movement size against the reference and whether amplitude held up
  /// across the set are only visible at this granularity.
  final List<MotionSessionRep> repetitions;

  /// Machine-readable reasons why a step was not measured, or only in part
  /// (engine allowlist, e.g. `no_complete_reps`, `low_coverage`).
  final List<String> reasonCodes;

  /// How often each allowlisted live cue fired during this step, keyed by
  /// cue code. Frequent amplitude cues, for example, are themselves
  /// evidence worth showing.
  final Map<String, int> cueCounts;

  /// Median observed movement size across reps, as percent of the exercise
  /// reference; null with no reps.
  double? get medianRomPctOfReference => medianOf(<double>[
    for (final MotionSessionRep rep in repetitions) rep.romPctOfReference,
  ]);

  /// The same in degrees.
  double? get medianRomDeg => medianOf(<double>[
    for (final MotionSessionRep rep in repetitions) rep.romDeg,
  ]);

  /// Median complete-movement duration in seconds; null with no reps.
  double? get medianTempoSeconds => medianOf(<double>[
    for (final MotionSessionRep rep in repetitions) rep.tempoSeconds,
  ]);

  /// Deterministic evidence sentences built only from engine measurements.
  /// Wording stays neutral and observational; nothing here scores, praises,
  /// or diagnoses, matching the engine's allowlisted-copy policy.
  List<String> get evidenceStatements {
    final List<String> statements = <String>[];
    final String typical = repetitions.length == 1 ? '' : 'typical ';
    final double? rom = medianRomPctOfReference;
    if (rom != null) {
      statements.add(
        'Your ${typical}range of motion was ${rom.round()}% of the reference '
        'range.',
      );
    }
    final double? tempo = medianTempoSeconds;
    if (tempo != null) {
      statements.add(
        '${typical.isEmpty ? 'The' : 'A typical'} repetition took '
        '${tempo.toStringAsFixed(1)} seconds.',
      );
    }
    final double? tracked = coverage;
    // Coverage is evidence about measured movements; a step with none has
    // no movement story to qualify.
    if (tracked != null && repetitions.isNotEmpty) {
      statements.add(
        'You were clearly in view for ${(tracked * 100).round()}% of the exercise.',
      );
    }
    return statements;
  }

  /// The parts of a score explain it, so [isBackup] leaves them out where there
  /// is no score. The account writes its summary from the numbers it receives.
  Map<String, Object?> toJson({required bool isBackup}) {
    final bool hasParts = !isBackup || overallScore != null;
    return <String, Object?>{
      'exercise_id': exerciseId,
      'assessed': assessed,
      'coverage': coverage,
      'completed_repetitions': completedRepetitions,
      'target_repetitions': targetRepetitions,
      if (status case final MotionStepStatus status) 'status': status.code,
      'overall_score': overallScore,
      'range_score': hasParts ? rangeScore : null,
      'tempo_score': hasParts ? tempoScore : null,
      'smoothness_score': hasParts ? smoothnessScore : null,
      'symmetry_score': hasParts ? symmetryScore : null,
      'repetitions': <Object?>[
        for (final MotionSessionRep rep in repetitions) rep.toJson(),
      ],
      'reason_codes': reasonCodes,
      'cue_counts': cueCounts,
    };
  }
}

/// One completed repetition's engine measurements.
class MotionSessionRep {
  const MotionSessionRep({
    required this.index,
    required this.side,
    required this.romDeg,
    required this.romPctOfReference,
    required this.tempoSeconds,
    required this.overallScore,
  });

  factory MotionSessionRep.fromEvaluation(Map<String, Object?> rep) =>
      MotionSessionRep(
        index: (rep['index']! as num).toInt(),
        side: rep['side']! as String,
        romDeg: (rep['rom_deg']! as num).toDouble(),
        romPctOfReference: (rep['rom_pct_of_reference']! as num).toDouble(),
        tempoSeconds: (rep['tempo_s']! as num).toDouble(),
        overallScore:
            ((rep['score']! as Map<String, Object?>)['overall']! as num)
                .toDouble(),
      );

  factory MotionSessionRep.fromJson(Map<String, Object?> json) =>
      MotionSessionRep(
        index: (json['index']! as num).toInt(),
        side: json['side']! as String,
        romDeg: (json['rom_deg']! as num).toDouble(),
        romPctOfReference: (json['rom_pct']! as num).toDouble(),
        tempoSeconds: (json['tempo_s']! as num).toDouble(),
        overallScore: (json['score'] as num?)?.toDouble(),
      );

  final int index;

  /// 'both' for bilateral exercises, 'left'/'right' for alternating ones.
  final String side;
  final double romDeg;
  final double romPctOfReference;
  final double tempoSeconds;

  /// Score of this repetition, or null in records of motion checks that
  /// were stored without scores.
  final double? overallScore;

  Map<String, Object?> toJson() => <String, Object?>{
    'index': index,
    'side': side,
    'rom_deg': romDeg,
    'rom_pct': romPctOfReference,
    'tempo_s': tempoSeconds,
    'score': overallScore,
  };
}

/// The middle value, or null without any.
double? medianOf(List<double> values) {
  if (values.isEmpty) return null;
  final List<double> sorted = List<double>.of(values)..sort();
  final int middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[middle];
  return (sorted[middle - 1] + sorted[middle]) / 2;
}
