import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_logger.dart';
import '../services/encrypted_cache_store.dart';
import '../services/restore_guard.dart';
import 'motion_analysis.dart' show motionCoachEngineVersion;
import 'motion_session_record.dart';

export 'motion_session_record.dart';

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

  /// [maximumEntries] as people read it.
  static const String maximumEntriesText = '1,000';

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
  /// Of two records with one id, the local one stays: the person watched it
  /// being created. The count of an exercise reaches the account before its
  /// report does, so another device can have the count alone. A measured record
  /// then takes the place of one without measurements, and never the reverse.
  ///
  /// Returns how many were added. One that is older than everything in a full
  /// history is not. [deletedThrough] does not remove the sessions in [kept].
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
    final Map<String, MotionSessionRecord> merged =
        <String, MotionSessionRecord>{
          for (final MotionSessionRecord entry in _entries.where(retained))
            entry.id: entry,
        };
    bool isChanged = merged.length != _entries.length;
    final Set<String> added = <String>{};
    for (final MotionSessionRecord entry in cloud.where(retained)) {
      final MotionSessionRecord? local = merged[entry.id];
      if (local != null && (local.isMeasured || !entry.isMeasured)) continue;
      if (local == null) added.add(entry.id);
      merged[entry.id] = entry;
      isChanged = true;
    }
    if (isChanged) await _replace(merged.values.toList());
    return added.where((String id) => byId(id) != null).length;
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
  ({MotionSessionRecord record, int repetitions, DateTime completedAt})?
  lastPracticeOf(String exerciseId) {
    for (final MotionSessionRecord entry in _entries) {
      final int repetitions = entry.repetitionsOf(exerciseId);
      if (repetitions > 0 && entry.isDateKnown) {
        return (
          record: entry,
          repetitions: repetitions,
          completedAt: entry.completedAt,
        );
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
    final double? usual = medianOf(earlier);
    if (_isNewCounting(step.exerciseId, record)) return null;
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

  /// Whether [record] is one of the first sessions after a change to what counts
  /// as a repetition. Smaller repetitions count since then, so the typical range
  /// can fall although nothing changed for the person.
  bool _isNewCounting(String exerciseId, MotionSessionRecord record) {
    int alike = 0;
    bool hasOther = false;
    for (final MotionSessionRecord entry in _entries) {
      if (!entry.completedAt.isBefore(record.completedAt) ||
          entry.repetitionsOf(exerciseId) == 0) {
        continue;
      }
      entry.engineVersion == record.engineVersion
          ? alike += 1
          : hasOther = true;
    }
    return record.engineVersion == motionCoachEngineVersion &&
        hasOther &&
        alike < _newCountingSessions;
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

  /// The latest three sessions before [record] with a repetition of
  /// [exerciseId], newest first. A range is missing where another engine version
  /// measured it differently.
  List<EarlierSession> sessionsBefore(
    MotionSessionRecord record,
    String exerciseId,
  ) => <EarlierSession>[
    for (final MotionSessionRecord entry
        in _entries
            .where(
              (entry) =>
                  entry.completedAt.isBefore(record.completedAt) &&
                  entry.repetitionsOf(exerciseId) > 0,
            )
            .take(3))
      (
        record: entry,
        repetitions: entry.repetitionsOf(exerciseId),
        rangeDegrees:
            measuringOf(entry.engineVersion) ==
                measuringOf(record.engineVersion)
            ? entry.steps
                  .where((step) => step.exerciseId == exerciseId)
                  .map((step) => step.medianRomDeg)
                  .nonNulls
                  .firstOrNull
                  ?.round()
            : null,
      ),
  ];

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

  /// The typical range of [exerciseId] in the latest sessions that measured it
  /// like the newest one, oldest first.
  List<MeasuredSession> rangesFor(String exerciseId, {int most = 6}) {
    final List<MeasuredSession> ranges = <MeasuredSession>[];
    String? version;
    for (final MotionSessionRecord entry in _entries) {
      if (ranges.length == most) break;
      // A video of an unknown day has no place on a scale of days.
      if (!entry.isDateKnown ||
          version != null && measuringOf(entry.engineVersion) != version) {
        continue;
      }
      for (final MotionSessionStep step in entry.steps) {
        if (step.exerciseId != exerciseId) continue;
        if (step.rangeInDegrees case (
          :final int you,
          :final int demonstration,
        )) {
          version ??= measuringOf(entry.engineVersion);
          ranges.add((
            completedAt: entry.completedAt,
            degrees: you,
            demonstration: demonstration,
          ));
          break;
        }
      }
    }
    return ranges.reversed.toList(growable: false);
  }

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

/// What a report shows of an earlier session: the typical range in degrees, when
/// it was measured in the same way.
typedef EarlierSession = ({
  MotionSessionRecord record,
  int repetitions,
  int? rangeDegrees,
});

/// The typical range of one exercise in one session, in degrees, and the range of
/// the demonstration.
typedef MeasuredSession = ({
  DateTime completedAt,
  int degrees,
  int demonstration,
});

enum RangeChange { similar, larger, smaller }

/// A change against the number of earlier [sessions] it was compared with.
typedef RangeComparison = ({RangeChange change, int sessions});

/// Sessions of an exercise that show what is usual for a person.
const int _usualSessions = 3;

/// Sessions of this version before a range is compared with older versions.
const int _newCountingSessions = 3;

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
  return medianOf(sessions.expand((List<double> ranges) => ranges).toList());
}

/// Engine versions that measure a repetition in the same way. Version 0.5.0
/// changed how repetitions are summed up, and 0.6.0 which ones count.
const Set<String> _alike = <String>{'0.4.0', '0.5.0', '0.6.0'};

bool _measuresAlike(String a, String b) =>
    a == b || _alike.contains(a) && _alike.contains(b);

/// A name for the way in which [engineVersion] measures a session. Only results
/// with the same name stand in one chart.
///
/// Version 0.6.0 has its own name although it measures a repetition like the two
/// before it. It also counts smaller repetitions, and a chart would show that as
/// a decline of the person.
String measuringOf(String engineVersion) =>
    engineVersion == '0.4.0' ? '0.5.0' : engineVersion;
