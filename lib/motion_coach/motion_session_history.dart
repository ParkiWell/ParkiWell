import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:motion_engine/motion_engine.dart'
    show
        SessionReport,
        combineScores,
        focusTexts,
        movementMatchScore,
        reasonLowCoverage;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../services/app_logger.dart';
import '../services/encrypted_cache_store.dart';
import '../services/restore_guard.dart';
import 'motion_analysis.dart' show motionCoachEngineVersion;
import 'motion_exercise_catalog.dart';

/// On-device history of guided routines and single-exercise reports.
///
/// Only derived results are kept: scores, repetition numbers, and the
/// sentences the engine wrote. Video and pose landmarks are never stored.
/// This store is the source of truth on the device. When the person is
/// signed in and has kept the backup toggle on, the scores and repetition
/// numbers also sync to their account through the offline mutation journal.
/// The written report stays on the device. [clear] removes every record.
///
/// It notifies its listeners after every change, wherever the change came from.
class MotionSessionHistory extends ChangeNotifier {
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
      notifyListeners();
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
    notifyListeners();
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

  /// Stores [entry] in place of the record with its id.
  Future<void> put(MotionSessionRecord entry) => _serialize(() async {
    if (!_loaded) await _load();
    await _replace(<MotionSessionRecord>[
      for (final MotionSessionRecord other in _entries)
        if (other.id != entry.id) other,
      entry,
    ]);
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

  /// Sessions since Monday, like the weekly goals in Practice.
  int sessionsThisWeek({DateTime? now}) {
    final DateTime today = (now ?? DateTime.now()).toLocal();
    final DateTime monday = DateTime(
      today.year,
      today.month,
      today.day - (today.weekday - DateTime.monday),
    );
    return _entries
        .where(
          (MotionSessionRecord entry) =>
              entry.isDateKnown &&
              !entry.completedAt.toLocal().isBefore(monday) &&
              !entry.completedAt.isAfter(today),
        )
        .length;
  }

  int get totalRepetitions => _entries.fold<int>(
    0,
    (int total, MotionSessionRecord entry) =>
        total + entry.completedRepetitions,
  );

  /// When the latest session was, or null when no date is known.
  DateTime? get lastSessionAt => _entries
      .where((MotionSessionRecord entry) => entry.isDateKnown)
      .firstOrNull
      ?.completedAt;

  /// The latest session with a repetition of [exerciseId], or null.
  ({int repetitions, DateTime completedAt})? lastPracticeOf(String exerciseId) {
    for (final MotionSessionRecord entry in _entries) {
      final int repetitions = entry.repetitionsOf(exerciseId);
      if (repetitions > 0 && entry.isDateKnown) {
        return (repetitions: repetitions, completedAt: entry.completedAt);
      }
    }
    return null;
  }

  /// Sessions and repetitions of every exercise that was practiced, the most
  /// sessions first and the more recent exercise first on a tie.
  List<ExercisePractice> get practiceByExercise {
    final Map<String, ExercisePractice> found = <String, ExercisePractice>{};
    for (final MotionSessionRecord entry in _entries) {
      for (final String id in <String>{
        for (final MotionSessionStep step in entry.steps) step.exerciseId,
      }) {
        final int repetitions = entry.repetitionsOf(id);
        if (repetitions == 0) continue;
        final ExercisePractice? before = found[id];
        found[id] = (
          exerciseId: id,
          sessions: (before?.sessions ?? 0) + 1,
          repetitions: (before?.repetitions ?? 0) + repetitions,
          last: before?.last ?? (entry.isDateKnown ? entry.completedAt : null),
        );
      }
    }
    // The insertion order is the order of the latest session, and a stable
    // sort would keep it. Dart's sort is not stable, so the date decides.
    return found.values.toList()..sort((a, b) {
      final int bySessions = b.sessions.compareTo(a.sessions);
      if (bySessions != 0) return bySessions;
      final DateTime never = DateTime(0);
      return (b.last ?? never).compareTo(a.last ?? never);
    });
  }

  /// The usual range of [exerciseId] before [record]. See [usualRangeOf].
  double? usualRangeBefore(MotionSessionRecord record, String exerciseId) =>
      usualRangeOf(exerciseId, <MotionSessionRecord>[
        for (final MotionSessionRecord entry in _entries)
          if (entry.completedAt.isBefore(record.completedAt)) entry,
      ]);

  /// How the range in [step] of [record] compares with the sessions before it,
  /// or null when there is nothing clear to say.
  ///
  /// A smaller range is named only when the camera saw the whole session, with
  /// at least four repetitions and a clear difference. Two measurements of the
  /// same movement can differ by a fifth, and the sentence could worry someone.
  RangeComparison? rangeComparedWithEarlier(
    MotionSessionRecord record,
    MotionSessionStep step,
  ) {
    final double? now = step.medianRomPctOfReference;
    final List<double> earlier = _earlierRanges(step.exerciseId, record);
    final double? usual = _median(earlier);
    if (now == null || usual == null || usual <= 0) return null;
    if (!record.isDateKnown) return null;
    if (step.repetitions.length < 3) return null;
    final double ratio = now / 100 / usual;
    final bool isClear =
        step.repetitions.length >= 4 && (step.coverage ?? 0) >= 0.95;
    final RangeChange? change = ratio >= 0.85 && ratio <= 1.2
        ? RangeChange.similar
        : ratio > 1.2
        ? RangeChange.larger
        : ratio < 0.7 && isClear
        ? RangeChange.smaller
        : null;
    return change == null ? null : (change: change, sessions: earlier.length);
  }

  /// The ranges of up to five sessions before [record], as shares of the
  /// reference range.
  List<double> _earlierRanges(String exerciseId, MotionSessionRecord record) =>
      <double>[
        for (final MotionSessionRecord entry in _entries)
          if (_measuresAlike(entry.engineVersion, record.engineVersion) &&
              entry.completedAt.isBefore(record.completedAt))
            for (final MotionSessionStep step in entry.steps)
              if (step.exerciseId == exerciseId && step.repetitions.length >= 3)
                step.medianRomPctOfReference! / 100,
      ].take(5).toList(growable: false);

  /// The score of the session before [record], or null.
  ///
  /// For a routine it is the last completed session of the same routine, and
  /// for a single exercise the last session that scored the exercise. Only
  /// scores of the same engine version are comparable.
  ({double score, DateTime completedAt})? resultBefore(
    MotionSessionRecord record,
  ) {
    if (!record.isDateKnown) return null;
    for (final MotionSessionRecord entry in _entries) {
      if (!entry.isDateKnown ||
          !_measuresAlike(entry.engineVersion, record.engineVersion) ||
          !entry.completedAt.isBefore(record.completedAt)) {
        continue;
      }
      if (!record.isSingleExercise) {
        if (entry.routineId == record.routineId &&
            !entry.endedEarly &&
            entry.overallScore != null) {
          return (score: entry.overallScore!, completedAt: entry.completedAt);
        }
        continue;
      }
      for (final MotionSessionStep step in entry.steps) {
        if (step.exerciseId == record.steps.first.exerciseId &&
            step.overallScore != null) {
          return (score: step.overallScore!, completedAt: entry.completedAt);
        }
      }
    }
    return null;
  }

  /// The scored results of [exerciseId] that can be compared with the newest
  /// one, oldest first. Only scores of the same engine version are comparable.
  List<({double score, DateTime completedAt})> resultsFor(String exerciseId) {
    final List<(MotionSessionRecord, double)> scored = _scored(exerciseId);
    return <({double score, DateTime completedAt})>[
      for (final (MotionSessionRecord entry, double score) in scored.reversed)
        if (_measuresAlike(entry.engineVersion, scored.first.$1.engineVersion))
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
    notifyListeners();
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

/// How often one exercise was practiced, and when last.
typedef ExercisePractice = ({
  String exerciseId,
  int sessions,
  int repetitions,
  DateTime? last,
});

enum RangeChange { similar, larger, smaller }

/// A change against the number of earlier [sessions] it was compared with.
typedef RangeComparison = ({RangeChange change, int sessions});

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

bool _isKnown(String exerciseId) => motionExerciseCatalog.any(
  (MotionExerciseDefinition exercise) => exercise.exerciseId == exerciseId,
);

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
  double? get medianRomPctOfReference => _median(<double>[
    for (final MotionSessionRep rep in repetitions) rep.romPctOfReference,
  ]);

  /// The same in degrees.
  double? get medianRomDeg => _median(<double>[
    for (final MotionSessionRep rep in repetitions) rep.romDeg,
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

/// Sessions of an exercise that show what is usual for a person.
const int _usualSessions = 3;

/// The median range of [exerciseId], in degrees, over the latest sessions in
/// [records], which are ordered from new to old. Null until there are enough
/// of them. Neither the live coach nor a report asks for more than about this.
double? usualRangeOf(String exerciseId, List<MotionSessionRecord> records) {
  final List<List<double>> sessions = <List<double>>[
    for (final MotionSessionRecord record in records)
      if (_measuresAlike(record.engineVersion, motionCoachEngineVersion))
        for (final MotionSessionStep step in record.steps)
          if (step.exerciseId == exerciseId && step.repetitions.isNotEmpty)
            <double>[
              for (final MotionSessionRep rep in step.repetitions) rep.romDeg,
            ],
  ].take(_usualSessions).toList();
  if (sessions.length < _usualSessions) return null;
  return _median(sessions.expand((List<double> ranges) => ranges).toList());
}

/// Whether two engine versions measure a repetition in the same way. Version
/// 0.5.0 changed how repetitions are summed up, and not how each one is
/// measured.
bool _measuresAlike(String a, String b) {
  String measuring(String version) => version == '0.4.0' ? '0.5.0' : version;
  return measuring(a) == measuring(b);
}

double? _median(List<double> values) {
  if (values.isEmpty) return null;
  final List<double> sorted = List<double>.of(values)..sort();
  final int middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[middle];
  return (sorted[middle - 1] + sorted[middle]) / 2;
}
