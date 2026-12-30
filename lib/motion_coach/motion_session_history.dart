import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';

import 'package:motion_engine/motion_engine.dart' show SessionReport;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../services/app_logger.dart';
import '../services/encrypted_cache_store.dart';
import '../services/restore_guard.dart';

/// On-device history of guided routines and single-exercise reports.
///
/// Only derived results are kept: scores, repetition numbers, and the
/// sentences the engine wrote. Video and pose landmarks are never stored.
/// This store is the source of truth on the device. When the person is
/// signed in and has kept the backup toggle on, the scores and repetition
/// numbers also sync to their account through the offline mutation journal.
/// The written report stays on the device. [clear] removes every record.
class MotionSessionHistory {
  /// Shared instance so screens reuse one decoded history instead of
  /// re-reading and re-parsing the store per screen visit.
  static final MotionSessionHistory shared = MotionSessionHistory();

  MotionSessionHistory({SharedPreferences? preferences})
    : _preferences = preferences;

  static const String storageKey = 'parkiwell_motion_session_history_v1';

  /// The oldest session is removed once this many are stored, which is about
  /// three years of daily practice. Preferences are read into memory as a
  /// whole when the app starts, and this many sessions take 1 to 3 MB there.
  /// The progress page says so before the first one is removed.
  static const int maximumEntries = 1000;

  /// Marks a compressed payload, which takes about a third of the space. A
  /// payload without it is the plain JSON that earlier versions stored.
  static const String _compressedPrefix = 'gz1:';

  /// From these sizes on, a payload is written and read on another isolate,
  /// so the page does not stop for it.
  static const int _isolateEntries = 50;
  static const int _isolateLength = 64 * 1024;

  SharedPreferences? _preferences;
  final EncryptedCacheStore _store = EncryptedCacheStore();
  List<MotionSessionRecord> _entries = const <MotionSessionRecord>[];
  bool _loaded = false;
  Future<void>? _pendingOperation;

  bool get isLoaded => _loaded;

  /// Newest first.
  List<MotionSessionRecord> get entries => _entries;

  Future<List<MotionSessionRecord>> load() => _serialize(_load);

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final Future<void>? previous = _pendingOperation;
    final Future<T> result = previous == null
        ? operation()
        : previous.then((_) => operation());
    final Future<void> completion = result.then<void>(
      (_) {},
      onError: (Object _) {},
    );
    _pendingOperation = completion;
    unawaited(
      completion.then((_) {
        if (identical(_pendingOperation, completion)) _pendingOperation = null;
      }),
    );
    return result;
  }

  Future<List<MotionSessionRecord>> _load() async {
    final SharedPreferences preferences = await _resolve();
    final String? raw = preferences.getString(storageKey);
    if (raw == null) {
      _entries = const <MotionSessionRecord>[];
      _loaded = true;
      return _entries;
    }
    // Motor-progression scores are health data: sealed like the main
    // cache. Legacy plaintext payloads are migrated on first read.
    final bool wasPlaintext = !raw.startsWith(
      EncryptedCacheStore.payloadPrefix,
    );
    bool backfilledIds = false;
    final String? opened = await _store.open(raw);
    if (opened == null && _store.keystoreUnavailable) {
      throw const KeystoreUnavailableException();
    }
    if (opened == null) {
      _entries = const <MotionSessionRecord>[];
    } else {
      final (
        List<MotionSessionRecord> entries,
        bool backfilled,
      ) = opened.length < _isolateLength
          ? _decode(opened)
          : await Isolate.run(() => _decode(opened));
      _entries = _newestFirst(entries);
      backfilledIds = backfilled;
    }
    _loaded = true;
    final bool rewritePlaintext =
        wasPlaintext && !_store.keystoreUnavailable && opened != null;
    // Records written before ids existed get one assigned exactly once;
    // persisting immediately keeps the id stable across launches, which
    // cloud sync depends on for dedupe.
    if (rewritePlaintext || backfilledIds) {
      await _write(_entries);
    }
    return _entries;
  }

  /// Persist a completed `session-evaluation.v1` document.
  Future<MotionSessionRecord> record(
    Map<String, Object?> evaluation, {
    required DateTime completedAt,
  }) async {
    final MotionSessionRecord entry = MotionSessionRecord.fromEvaluation(
      evaluation,
      completedAt: completedAt,
    );
    await add(entry);
    return entry;
  }

  MotionSessionRecord? byId(String id) {
    for (final MotionSessionRecord entry in _entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  /// Remove one session; returns whether it existed.
  Future<bool> removeById(String id) => _serialize(() async {
    if (!_loaded) await _load();
    final List<MotionSessionRecord> next = <MotionSessionRecord>[
      for (final MotionSessionRecord entry in _entries)
        if (entry.id != id) entry,
    ];
    if (next.length == _entries.length) return false;
    await _replace(next);
    return true;
  });

  /// Merge records restored from the account backend into local history.
  ///
  /// Union by id with local-wins on collision: the local copy is the one
  /// the person watched being created, and cloud rows can only ever be
  /// older uploads of the same session. Returns how many were added. One that
  /// is older than everything in a full history is not. [deletedThrough] does
  /// not remove the sessions in [kept].
  Future<int> mergeFromCloud(
    List<MotionSessionRecord> cloud, {
    Set<String> deletedIds = const <String>{},
    DateTime? deletedThrough,
    Set<String> kept = const <String>{},
  }) => _serialize(() async {
    if (!_loaded) await _load();
    bool retained(MotionSessionRecord entry) =>
        !deletedIds.contains(entry.id) &&
        (deletedThrough == null ||
            kept.contains(entry.id) ||
            entry.completedAt.isAfter(deletedThrough));
    final List<MotionSessionRecord> local = _entries.where(retained).toList();
    final Set<String> known = <String>{
      for (final MotionSessionRecord entry in local) entry.id,
    };
    final List<MotionSessionRecord> added = <MotionSessionRecord>[
      for (final MotionSessionRecord entry in cloud)
        if (retained(entry) && known.add(entry.id)) entry,
    ];
    if (added.isNotEmpty || local.length != _entries.length) {
      await _replace(<MotionSessionRecord>[...local, ...added]);
    }
    return added.where((entry) => byId(entry.id) != null).length;
  });

  /// Gives every session the id that [newId] returns for its present one.
  Future<void> renewIds(String Function(String id) newId) =>
      _serialize(() async {
        if (!_loaded) await _load();
        if (_entries.isEmpty) return;
        await _replace(<MotionSessionRecord>[
          for (final MotionSessionRecord entry in _entries)
            MotionSessionRecord.fromJson(<String, Object?>{
              ...entry.toLocalJson(),
              'id': newId(entry.id),
            }),
        ]);
      });

  /// Persist an already-parsed record.
  Future<void> add(MotionSessionRecord entry) => _serialize(() async {
    if (!_loaded) await _load();
    if (byId(entry.id) != null) return;
    await _replace(<MotionSessionRecord>[..._entries, entry]);
  });

  /// Versioned export of every stored session, for the person to share or
  /// keep. Contains only what this store holds: derived scores, counts, and
  /// the engine's written reports. Export is always an explicit user action,
  /// mirroring the app's backup export.
  String exportJson() =>
      const JsonEncoder.withIndent('  ').convert(<String, Object?>{
        'format': 'parkiwell-motion-history',
        'format_version': 1,
        'exported_at': DateTime.now().toIso8601String(),
        'session_count': _entries.length,
        'sessions': <Object?>[
          for (final MotionSessionRecord entry in _entries) entry.toLocalJson(),
        ],
      });

  Future<void> clear() =>
      _serialize(() => _replace(const <MotionSessionRecord>[]));

  Future<List<String>> removeThrough(DateTime cutoff) => _serialize(() async {
    if (!_loaded) await _load();
    final List<String> removed = <String>[];
    final List<MotionSessionRecord> retained = <MotionSessionRecord>[];
    for (final MotionSessionRecord entry in _entries) {
      if (entry.completedAt.isAfter(cutoff)) {
        retained.add(entry);
      } else {
        removed.add(entry.id);
      }
    }
    if (removed.isNotEmpty) await _replace(retained);
    return removed;
  });

  /// Most recent score for each exercise, newest first, for a trend view.
  List<double> scoreTrendFor(String exerciseId) {
    final List<double> scores = <double>[];
    for (final MotionSessionRecord entry in _entries) {
      for (final MotionSessionStep step in entry.steps) {
        if (step.exerciseId == exerciseId && step.overallScore != null) {
          scores.add(step.overallScore!);
        }
      }
    }
    return scores;
  }

  /// Consecutive calendar days with at least one completed session, ending
  /// today or yesterday. A streak survives until a full day is missed, so
  /// this morning's not-yet-done session does not read as a broken streak.
  int currentStreakDays({DateTime? now}) {
    if (_entries.isEmpty) return 0;
    final Set<DateTime> days = <DateTime>{
      for (final MotionSessionRecord entry in _entries)
        DateTime(
          entry.completedAt.toLocal().year,
          entry.completedAt.toLocal().month,
          entry.completedAt.toLocal().day,
        ),
    };
    final DateTime local = (now ?? DateTime.now()).toLocal();
    // Calendar-safe decrement: the constructor normalizes day 0 to the last
    // day of the previous month and always lands on that day's real local
    // midnight. Subtracting a flat 24 hours would drift across daylight
    // saving transitions and read an unbroken streak as ended.
    DateTime previousDay(DateTime day) =>
        DateTime(day.year, day.month, day.day - 1);
    DateTime cursor = DateTime(local.year, local.month, local.day);
    if (!days.contains(cursor)) {
      cursor = previousDay(cursor);
      if (!days.contains(cursor)) return 0;
    }
    int streak = 0;
    while (days.contains(cursor)) {
      streak += 1;
      cursor = previousDay(cursor);
    }
    return streak;
  }

  /// Sessions completed in the seven days ending [now], inclusive.
  int sessionsInLastWeek({DateTime? now}) {
    final DateTime end = (now ?? DateTime.now()).toLocal();
    final DateTime start = end.subtract(const Duration(days: 7));
    return _entries.where((MotionSessionRecord entry) {
      final DateTime completed = entry.completedAt.toLocal();
      return completed.isAfter(start) && !completed.isAfter(end);
    }).length;
  }

  /// The most recent assessed appearance of [exerciseId] across sessions,
  /// or null if it has never been scored.
  ({double score, int repetitions, DateTime completedAt})? lastResultFor(
    String exerciseId,
  ) {
    for (final MotionSessionRecord entry in _entries) {
      for (final MotionSessionStep step in entry.steps) {
        if (step.exerciseId == exerciseId && step.overallScore != null) {
          return (
            score: step.overallScore!,
            repetitions: step.completedRepetitions,
            completedAt: entry.completedAt,
          );
        }
      }
    }
    return null;
  }

  /// The latest score of the exercise in [record] from a session before it, or
  /// null. Only scores of the same engine version are comparable.
  ({double score, DateTime completedAt})? resultBefore(
    MotionSessionRecord record,
  ) {
    final String exerciseId = record.steps.first.exerciseId;
    for (final MotionSessionRecord entry in _entries) {
      if (entry.engineVersion != record.engineVersion ||
          !entry.completedAt.isBefore(record.completedAt)) {
        continue;
      }
      for (final MotionSessionStep step in entry.steps) {
        if (step.exerciseId == exerciseId && step.overallScore != null) {
          return (score: step.overallScore!, completedAt: entry.completedAt);
        }
      }
    }
    return null;
  }

  /// The exercise with the most scored results, the more recent one on a
  /// tie, or null when nothing has been scored.
  String? get mostPracticedExerciseId {
    final Map<String, int> counts = <String, int>{};
    for (final MotionSessionRecord entry in _entries) {
      for (final MotionSessionStep step in entry.steps) {
        if (step.overallScore == null) continue;
        counts.update(step.exerciseId, (int n) => n + 1, ifAbsent: () => 1);
      }
    }
    String? most;
    for (final MapEntry<String, int> entry in counts.entries) {
      if (most == null || entry.value > counts[most]!) most = entry.key;
    }
    return most;
  }

  /// The scored results of [exerciseId] that can be compared with the newest
  /// one, oldest first. Only scores of the same engine version are comparable.
  List<({double score, DateTime completedAt})> resultsFor(String exerciseId) {
    final List<(MotionSessionRecord, double)> scored = _scored(exerciseId);
    return <({double score, DateTime completedAt})>[
      for (final (MotionSessionRecord entry, double score) in scored.reversed)
        if (entry.engineVersion == scored.first.$1.engineVersion)
          (score: score, completedAt: entry.completedAt),
    ];
  }

  /// How often [exerciseId] was scored, by any engine version.
  int scoredCountFor(String exerciseId) => _scored(exerciseId).length;

  /// Every score of [exerciseId] with its session, newest first.
  List<(MotionSessionRecord, double)> _scored(String exerciseId) =>
      <(MotionSessionRecord, double)>[
        for (final MotionSessionRecord entry in _entries)
          for (final MotionSessionStep step in entry.steps)
            if (step.exerciseId == exerciseId && step.overallScore != null)
              (entry, step.overallScore!),
      ];

  List<MotionSessionRecord> _newestFirst(List<MotionSessionRecord> values) {
    final List<MotionSessionRecord> sorted = values.toList()
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
    return List<MotionSessionRecord>.unmodifiable(sorted.take(maximumEntries));
  }

  Future<void> _replace(List<MotionSessionRecord> entries) async {
    final List<MotionSessionRecord> next = _newestFirst(entries);
    await _write(next);
    _entries = next;
    _loaded = true;
  }

  Future<void> _write(List<MotionSessionRecord> entries) async {
    await RestoreGuard.finishRollBack();
    final SharedPreferences preferences = await _resolve();
    if (entries.isEmpty) {
      if (!await preferences.remove(storageKey)) {
        throw StateError('Motion history could not be cleared');
      }
      return;
    }
    final String payload = entries.length < _isolateEntries
        ? _encode(entries)
        : await Isolate.run(() => _encode(entries));
    if (!await preferences.setString(storageKey, await _store.seal(payload))) {
      throw StateError('Motion history could not be saved');
    }
  }

  Future<SharedPreferences> _resolve() async =>
      _preferences ??= await SharedPreferences.getInstance();

  static String _encode(List<MotionSessionRecord> entries) {
    final String json = jsonEncode(<Object?>[
      for (final MotionSessionRecord entry in entries) entry.toLocalJson(),
    ]);
    return '$_compressedPrefix${base64Encode(gzip.encode(utf8.encode(json)))}';
  }

  static (List<MotionSessionRecord>, bool) _decode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(
        raw.startsWith(_compressedPrefix)
            ? utf8.decode(
                gzip.decode(
                  base64Decode(raw.substring(_compressedPrefix.length)),
                ),
              )
            : raw,
      );
    } on FormatException {
      return (const <MotionSessionRecord>[], false);
    }
    if (decoded is! List<Object?>) {
      return (const <MotionSessionRecord>[], false);
    }
    // Entries are decoded one at a time: a single record written by a future
    // or corrupted build must cost that one entry, never the whole history.
    final List<MotionSessionRecord> entries = <MotionSessionRecord>[];
    bool backfilled = false;
    for (final Object? value in decoded) {
      try {
        final Map<String, Object?> json = value! as Map<String, Object?>;
        if (json['id'] is! String) backfilled = true;
        entries.add(MotionSessionRecord.fromJson(json));
      } on Object catch (error, stackTrace) {
        AppLogger().warning(
          'Dropped one unreadable motion session record',
          error,
          stackTrace,
        );
        continue;
      }
    }
    return (List<MotionSessionRecord>.unmodifiable(entries), backfilled);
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
    return MotionSessionRecord(
      id: id ?? const Uuid().v4(),
      completedAt: completedAt,
      routineId: routine['routine_id']! as String,
      routineName: routine['display_name']! as String,
      engineVersion: evaluation['engine_version']! as String,
      overallScore: (overall['score'] as num?)?.toDouble(),
      endedEarly: endedEarly,
      assessedSteps: (overall['assessed_steps']! as num).toInt(),
      totalSteps: (overall['total_steps']! as num).toInt(),
      strengths: List<String>.from(summary['strengths']! as List<Object?>),
      focusAreas: List<String>.from(summary['focus_areas']! as List<Object?>),
      steps: (evaluation['steps']! as List<Object?>)
          .map(
            (Object? value) => MotionSessionStep.fromEvaluation(
              value! as Map<String, Object?>,
            ),
          )
          .toList(growable: false),
    );
  }

  /// A single exercise that was measured from a recording.
  ///
  /// [report] supplies the score. Without one the record keeps the measured
  /// repetitions and carries no score.
  factory MotionSessionRecord.fromMotionCheck({
    required String exerciseId,
    required String exerciseTitle,
    required DateTime completedAt,
    required bool assessed,
    required double coverage,
    required int targetRepetitions,
    required List<MotionSessionRep> repetitions,
    required String engineVersion,
    SessionReport? report,
    String? id,
  }) => MotionSessionRecord(
    id: id ?? const Uuid().v4(),
    completedAt: completedAt,
    routineId: 'check:$exerciseId',
    routineName: exerciseTitle,
    engineVersion: engineVersion,
    overallScore: report?.score,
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
        completedRepetitions: repetitions.length,
        targetRepetitions: targetRepetitions,
        overallScore: report?.score,
        rangeScore: null,
        tempoScore: null,
        smoothnessScore: null,
        symmetryScore: null,
        repetitions: repetitions,
      ),
    ],
  );

  factory MotionSessionRecord.fromJson(Map<String, Object?> json) =>
      MotionSessionRecord(
        id: json['id'] as String? ?? const Uuid().v4(),
        completedAt: DateTime.parse(json['completed_at']! as String).toLocal(),
        routineId: json['routine_id']! as String,
        routineName: json['routine_name']! as String,
        engineVersion: json['engine_version']! as String,
        overallScore: (json['overall_score'] as num?)?.toDouble(),
        endedEarly: json['ended_early'] == true,
        assessedSteps: (json['assessed_steps']! as num).toInt(),
        totalSteps: (json['total_steps']! as num).toInt(),
        strengths: List<String>.from(json['strengths']! as List<Object?>),
        focusAreas: List<String>.from(json['focus_areas']! as List<Object?>),
        steps: (json['steps']! as List<Object?>)
            .map(
              (Object? value) =>
                  MotionSessionStep.fromJson(value! as Map<String, Object?>),
            )
            .toList(growable: false),
        report: _reportFromJson(json['report']),
      );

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
  final DateTime completedAt;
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

  int get completedRepetitions => steps.fold<int>(
    0,
    (int total, MotionSessionStep step) => total + step.completedRepetitions,
  );

  /// The record as this device stores it, with the written report.
  Map<String, Object?> toLocalJson() => <String, Object?>{
    ...toJson(),
    if (report case final SessionReport report) 'report': report.toJson(),
  };

  /// The record as account backup sends it. The written report is left out,
  /// because the backup disclosure covers only scores and repetition data.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'completed_at': completedAt.toUtc().toIso8601String(),
    'routine_id': routineId,
    'routine_name': routineName,
    'engine_version': engineVersion,
    'overall_score': overallScore,
    if (endedEarly) 'ended_early': true,
    'assessed_steps': assessedSteps,
    'total_steps': totalSteps,
    'strengths': strengths,
    'focus_areas': focusAreas,
    'steps': <Object?>[
      for (final MotionSessionStep step in steps) step.toJson(),
    ],
  };
}

class MotionSessionStep {
  const MotionSessionStep({
    required this.exerciseId,
    required this.assessed,
    this.coverage,
    required this.completedRepetitions,
    required this.targetRepetitions,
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
    return MotionSessionStep(
      exerciseId: step['exercise_id']! as String,
      assessed: step['assessed']! as bool,
      coverage: (step['coverage'] as num?)?.toDouble(),
      completedRepetitions: (step['completed_repetitions']! as num).toInt(),
      targetRepetitions: (step['target_repetitions']! as num).toInt(),
      overallScore: (score?['overall'] as num?)?.toDouble(),
      rangeScore: (score?['range'] as num?)?.toDouble(),
      tempoScore: (score?['tempo'] as num?)?.toDouble(),
      smoothnessScore: (score?['smoothness'] as num?)?.toDouble(),
      symmetryScore: (score?['symmetry'] as num?)?.toDouble(),
      repetitions: (step['repetitions'] as List<Object?>? ?? const <Object?>[])
          .map(
            (Object? value) =>
                MotionSessionRep.fromEvaluation(value! as Map<String, Object?>),
          )
          .toList(growable: false),
      reasonCodes: List<String>.from(
        step['reason_codes'] as List<Object?>? ?? const <Object?>[],
      ),
      cueCounts: <String, int>{
        for (final Object? cue
            in step['cues'] as List<Object?>? ?? const <Object?>[])
          if (cue is Map<String, Object?> && cue['code'] is String)
            cue['code']! as String: (cue['count'] as num?)?.toInt() ?? 0,
      },
    );
  }

  factory MotionSessionStep.fromJson(
    Map<String, Object?> json,
  ) => MotionSessionStep(
    exerciseId: json['exercise_id']! as String,
    assessed: json['assessed']! as bool,
    coverage: (json['coverage'] as num?)?.toDouble(),
    completedRepetitions: (json['completed_repetitions']! as num).toInt(),
    targetRepetitions: (json['target_repetitions']! as num).toInt(),
    overallScore: (json['overall_score'] as num?)?.toDouble(),
    rangeScore: (json['range_score'] as num?)?.toDouble(),
    tempoScore: (json['tempo_score'] as num?)?.toDouble(),
    smoothnessScore: (json['smoothness_score'] as num?)?.toDouble(),
    symmetryScore: (json['symmetry_score'] as num?)?.toDouble(),
    // Absent in records written before per-rep evidence was stored.
    repetitions: (json['repetitions'] as List<Object?>? ?? const <Object?>[])
        .map(
          (Object? value) =>
              MotionSessionRep.fromJson(value! as Map<String, Object?>),
        )
        .toList(growable: false),
    reasonCodes: List<String>.from(
      json['reason_codes'] as List<Object?>? ?? const <Object?>[],
    ),
    cueCounts: <String, int>{
      for (final MapEntry<String, Object?> entry
          in (json['cue_counts'] as Map<String, Object?>? ??
                  const <String, Object?>{})
              .entries)
        entry.key: (entry.value as num?)?.toInt() ?? 0,
    },
  );

  final String exerciseId;
  final bool assessed;

  /// Fraction of camera frames the engine could measure for this step, or
  /// null for records stored before coverage was kept.
  final double? coverage;
  final int completedRepetitions;
  final int targetRepetitions;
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

  /// Machine-readable reasons a step went unassessed (engine allowlist,
  /// e.g. `no_complete_reps`, `low_coverage`). Empty for assessed steps.
  final List<String> reasonCodes;

  /// How often each allowlisted live cue fired during this step, keyed by
  /// cue code. Frequent amplitude cues, for example, are themselves
  /// evidence worth showing.
  final Map<String, int> cueCounts;

  /// Last complete repetition's amplitude as a fraction of the first's, or
  /// null with fewer than three reps (mirroring the engine's own rule that
  /// a sequence needs at least three points to be worth reading).
  double? get amplitudeLastFirstRatio {
    if (repetitions.length < 3) return null;
    final double first = repetitions.first.romPctOfReference;
    if (first <= 0) return null;
    return repetitions.last.romPctOfReference / first;
  }

  /// Median observed movement size across reps, as percent of the exercise
  /// reference; null with no reps.
  double? get medianRomPctOfReference => _median(<double>[
    for (final MotionSessionRep rep in repetitions) rep.romPctOfReference,
  ]);

  /// Median complete-movement duration in seconds; null with no reps.
  double? get medianTempoSeconds => _median(<double>[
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
    final double? ratio = amplitudeLastFirstRatio;
    if (ratio != null) {
      statements.add(
        'The first repetition reached '
        '${repetitions.first.romPctOfReference.round()}% of the reference '
        'range, and the last reached '
        '${repetitions.last.romPctOfReference.round()}%.',
      );
    }
    return statements;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'exercise_id': exerciseId,
    'assessed': assessed,
    'coverage': coverage,
    'completed_repetitions': completedRepetitions,
    'target_repetitions': targetRepetitions,
    'overall_score': overallScore,
    'range_score': rangeScore,
    'tempo_score': tempoScore,
    'smoothness_score': smoothnessScore,
    'symmetry_score': symmetryScore,
    'repetitions': <Object?>[
      for (final MotionSessionRep rep in repetitions) rep.toJson(),
    ],
    'reason_codes': reasonCodes,
    'cue_counts': cueCounts,
  };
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

double? _median(List<double> values) {
  if (values.isEmpty) return null;
  final List<double> sorted = List<double>.of(values)..sort();
  final int middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[middle];
  return (sorted[middle - 1] + sorted[middle]) / 2;
}
