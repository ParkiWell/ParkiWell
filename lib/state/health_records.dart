import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/dose_log.dart';
import 'package:parkiwell/services/longitudinal_analytics.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/utils/log_timestamp.dart';

import 'account_state.dart';
import 'practice_log.dart';

/// The health records in memory, the insights computed from them, and the form
/// in which the cache and a backup file hold them.
///
/// Nothing here writes to the device. [RecordSync] keeps these lists in step
/// with the cache, the queue of changes, and the account.
class HealthRecords {
  HealthRecords({required AccountState account, required PracticeLog practice})
    : _account = account,
      _practice = practice;

  final AccountState _account;
  final PracticeLog _practice;
  final AppLogger _logger = AppLogger();
  final LongitudinalAnalytics _longitudinalAnalytics =
      const LongitudinalAnalytics();

  /// Symptom entries, newest first. See [SymptomRow]. The entry at each
  /// position has its id at the same position of [logIDs].
  List<List<String>> log = [];
  List<String> logIDs = [];

  /// Medications. See [MedicationRow]. The ids are in [scheduleIDs].
  List<List<String>> schedule = [];
  List<String> scheduleIDs = [];
  final List<Map<String, dynamic>> medicationEvents = [];

  /// The recorded doses out of [medicationEvents]. All screens share one
  /// reading of them, and only a changed event is read again.
  DoseLog get doses => _doses.isFrom(medicationEvents)
      ? _doses
      : _doses = DoseLog.read(medicationEvents, earlier: _doses);
  DoseLog _doses = DoseLog.empty;

  String _zone = _zoneNow();

  static String _zoneNow() {
    final now = DateTime.now();
    return '${now.timeZoneName} ${now.timeZoneOffset}';
  }

  /// Drops the dose times that were read, because they are times on the clock
  /// of this device, and it can be in another time zone after a pause. Returns
  /// true when it is, and the screens then have to show other times.
  bool followTimeZone() {
    _doses = DoseLog.empty;
    final zone = _zoneNow();
    if (zone == _zone) return false;
    _zone = zone;
    invalidateAnalytics();
    return true;
  }

  LongitudinalAnalyticsResult? _analyticsCache;
  int _healthDataVersion = 0;

  int get healthDataVersion => _healthDataVersion;

  LongitudinalAnalyticsResult get longitudinalInsights {
    return _analyticsCache ??= _longitudinalAnalytics.analyze(
      symptoms: _symptomObservations(),
      medicationEvents: _medicationAdherenceEvents(),
      therapySessions: _therapyObservations(),
    );
  }

  void invalidateAnalytics() {
    _analyticsCache = null;
    _healthDataVersion += 1;
  }

  Iterable<SymptomObservation> _symptomObservations() sync* {
    for (final entry in log) {
      if (entry.length < 3) continue;
      final row = SymptomRow(entry);
      final occurredAt = parseLogTimestamp(row.time);
      if (occurredAt == null) continue;
      yield SymptomObservation(
        occurredAt: occurredAt,
        severity: _severityScore(row.severity),
        symptom: row.symptom,
      );
    }
  }

  Iterable<MedicationAdherenceEvent> _medicationAdherenceEvents() sync* {
    for (final event in medicationEvents) {
      final scheduledAt = DateTime.tryParse(
        event['scheduled_at']?.toString() ?? '',
      );
      if (scheduledAt == null) continue;
      final takenAt = DateTime.tryParse(event['taken_at']?.toString() ?? '');
      yield MedicationAdherenceEvent(
        medicationName: event['medication_name']?.toString() ?? 'Medication',
        scheduledAt: scheduledAt,
        takenAt: event['status'] == 'taken' ? takenAt : null,
      );
    }
  }

  Iterable<TherapyObservation> _therapyObservations() sync* {
    for (final session in _practice.recoverySessions) {
      final completedAt = _practice.parseSessionDate(session['completed_at']);
      if (completedAt == null) continue;
      yield TherapyObservation(
        completedAt: completedAt,
        therapyType: session['type']?.toString() ?? 'therapy',
      );
    }
  }

  double _severityScore(String severity) {
    switch (severity.trim().toLowerCase()) {
      case 'very mild':
        return 1;
      case 'mild':
        return 2;
      case 'moderate':
        return 3;
      case 'severe':
        return 4;
      case 'very severe':
        return 5;
      default:
        return double.tryParse(severity) ?? 0;
    }
  }

  /// Puts the symptom entries in order. The caller tells the screens once the
  /// change is stored, so that no screen is drawn in the middle of a save.
  void sortTime({bool descending = true}) {
    if (log.length <= 1) return;

    try {
      // Parse each timestamp once up front; the comparator otherwise
      // re-parses strings O(n log n) times per sort.
      final parsed = List<DateTime?>.generate(
        log.length,
        (i) => parseLogTimestamp(SymptomRow(log[i]).time),
        growable: false,
      );
      final order = List<int>.generate(log.length, (i) => i);
      order.sort((a, b) {
        final dateA = parsed[a];
        final dateB = parsed[b];

        if (dateA == null && dateB == null) return a.compareTo(b);
        if (dateA == null) return 1;
        if (dateB == null) return -1;

        return descending ? dateB.compareTo(dateA) : dateA.compareTo(dateB);
      });

      sortLog(order);
    } catch (e) {
      _logger.error('Error sorting time', e);
    }
  }

  void sortLog(List<int> order) {
    final oldLogs = List<List<String>>.from(
      log.map((entry) => List<String>.from(entry)),
    );
    final oldLogIds = List<String>.from(logIDs);

    final sortedLogs = <List<String>>[];
    final sortedLogIds = <String>[];

    for (final index in order) {
      if (index < 0 || index >= oldLogs.length) continue;
      sortedLogs.add(oldLogs[index]);
      sortedLogIds.add(index < oldLogIds.length ? oldLogIds[index] : '');
    }

    log
      ..clear()
      ..addAll(sortedLogs);
    logIDs
      ..clear()
      ..addAll(sortedLogIds);
  }

  /// Everything that the cache and a backup file store about this person,
  /// except the community and the Motion Coach results.
  Map<String, dynamic> toSnapshot() {
    return <String, dynamic>{
      'version': 1,
      'cached_at': DateTime.now().toIso8601String(),
      'profile': <String, dynamic>{
        'name': _account.name,
        'email': _account.email,
        'age': _account.age,
        'image': _account.image,
        'post_num': _account.postNum,
        'exer_num': _practice.exerNum,
        'first_time': _account.firstTime,
      },
      'recovery_progress': <String, dynamic>{
        'weekly_speech_goal': _practice.weeklySpeechExerciseGoal,
        'weekly_physical_goal': _practice.weeklyPhysicalExerciseGoal,
        'sessions': _practice.recoverySessions
            .map((session) => Map<String, dynamic>.from(session))
            .toList(),
      },
      'logs': List<Map<String, dynamic>>.generate(
        log.length,
        (index) => SymptomRow(
          log[index],
        ).toRecord(index < logIDs.length ? logIDs[index] : ''),
      ),
      'schedules': List<Map<String, dynamic>>.generate(
        schedule.length,
        (index) => MedicationRow(
          schedule[index],
        ).toRecord(index < scheduleIDs.length ? scheduleIDs[index] : ''),
      ),
      'medication_events': medicationEvents
          .map((event) => Map<String, dynamic>.from(event))
          .toList(),
    };
  }

  /// Replaces what is in memory with a [snapshot] from [toSnapshot]. It also
  /// reads the ones of earlier versions.
  void applySnapshot(Map<String, dynamic> snapshot) {
    final profile = snapshot['profile'];
    if (profile is Map) {
      final profileMap = Map<String, dynamic>.from(profile);
      _account.name = profileMap['name']?.toString() ?? '[Name]';
      _account.email = profileMap['email']?.toString() ?? '[Email]';
      _account.age = (profileMap['age'] as num?)?.toInt() ?? 0;
      _account.image = _account.effectiveProfileImage(
        profileMap['image']?.toString(),
      );
      _account.postNum =
          (profileMap['post_num'] as num?)?.toInt() ?? _account.postNum;
      _practice.exerNum =
          (profileMap['exer_num'] as num?)?.toInt() ?? _practice.exerNum;
      _account.firstTime =
          profileMap['first_time'] as bool? ?? _account.firstTime;
    }

    final recoveryProgress = snapshot['recovery_progress'];
    if (recoveryProgress is Map) {
      final progressMap = Map<String, dynamic>.from(recoveryProgress);
      _practice.weeklySpeechExerciseGoal =
          (progressMap['weekly_speech_goal'] as num?)?.toInt() ??
          _practice.weeklySpeechExerciseGoal;
      _practice.weeklyPhysicalExerciseGoal =
          (progressMap['weekly_physical_goal'] as num?)?.toInt() ??
          _practice.weeklyPhysicalExerciseGoal;

      _practice.recoverySessions.clear();
      final sessions = progressMap['sessions'];
      if (sessions is List) {
        _practice.recoverySessions.addAll(
          sessions
              .whereType<Map>()
              .map(_practice.normalizedRecoverySession)
              .whereType<Map<String, dynamic>>(),
        );
      } else {
        for (final id
            in progressMap['completed_exercise_video_ids'] as List<dynamic>? ??
                const <dynamic>[]) {
          _practice.addLegacyRecoverySession(
            PracticeLog.recoveryTypePhysical,
            id.toString(),
          );
        }
        for (final id
            in progressMap['completed_speech_video_ids'] as List<dynamic>? ??
                const <dynamic>[]) {
          _practice.addLegacyRecoverySession(
            PracticeLog.recoveryTypeSpeech,
            id.toString(),
          );
        }
      }
      _practice.exerNum = _practice.totalRecoverySessions;
    }

    log
      ..clear()
      ..addAll(
        (snapshot['logs'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map(SymptomRow.fromRecord),
      );

    logIDs
      ..clear()
      ..addAll(
        (snapshot['logs'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map(
              (entry) =>
                  Map<String, dynamic>.from(entry)['id']?.toString() ?? '',
            ),
      );

    schedule
      ..clear()
      ..addAll(
        (snapshot['schedules'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map(MedicationRow.fromRecord),
      );

    scheduleIDs
      ..clear()
      ..addAll(
        (snapshot['schedules'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map(
              (entry) =>
                  Map<String, dynamic>.from(entry)['id']?.toString() ?? '',
            ),
      );

    medicationEvents
      ..clear()
      ..addAll(
        (snapshot['medication_events'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((event) => Map<String, dynamic>.from(event)),
      );

    invalidateAnalytics();
  }

  /// Puts the [pending] changes of the queue into the lists of records. They
  /// are newer than the cache and than what the account returned.
  ///
  /// After a load, [refused] has the changes that the server refused and whose
  /// record was here before and is not in the account. Such a record stays. Any
  /// other refused change can be older than what is here, so it waits on its
  /// own page until the person decides. [changes] has what was queued
  /// meanwhile, and [versions] the time of each loaded row. A row that another
  /// device changed later stays.
  void applyChanges({
    required Iterable<SyncMutation> pending,
    Iterable<SyncMutation> refused = const <SyncMutation>[],
    Iterable<SyncMutation> changes = const <SyncMutation>[],
    Map<String, DateTime?> versions = const <String, DateTime?>{},
  }) {
    // A guest has every record in the queue, so each lookup must be fast.
    // A record without an id keeps its place under a key of its own.
    const noId = '\u0000';
    Map<String, List<String>> byId(
      List<String> ids,
      List<List<String>> records,
    ) => <String, List<String>>{
      for (var i = 0; i < records.length; i += 1)
        i < ids.length && ids[i].isNotEmpty ? ids[i] : '$noId$i': records[i],
    };
    Map<String, Map<String, dynamic>> mapsById(
      List<Map<String, dynamic>> records,
    ) => <String, Map<String, dynamic>>{
      for (final (index, record) in records.indexed)
        record['id']?.toString() ?? '$noId$index': record,
    };

    final logs = byId(logIDs, log);
    final schedules = byId(scheduleIDs, schedule);
    final sessions = mapsById(_practice.recoverySessions);
    final events = mapsById(medicationEvents);
    for (final mutation in <SyncMutation>[
      ...refused,
      for (final change in changes)
        if (!(versions[change.entityKey]?.isAfter(change.clientUpdatedAt) ??
            false))
          change,
      ...pending,
    ]) {
      final id = mutation.entityId;
      final isDeletion = mutation.operation == SyncMutationOperation.delete;
      switch (mutation.entityType) {
        case SyncEntityType.log:
          isDeletion
              ? logs.remove(id)
              : logs[id] = SymptomRow.fromRecord(mutation.payload);
        case SyncEntityType.schedule:
          isDeletion
              ? schedules.remove(id)
              : schedules[id] = MedicationRow.fromRecord(mutation.payload);
        case SyncEntityType.recoverySession:
          final session = isDeletion
              ? null
              : _practice.normalizedRecoverySession(<String, dynamic>{
                  ...mutation.payload,
                  'id': id,
                });
          if (isDeletion) sessions.remove(id);
          if (session != null) sessions[id] = session;
        case SyncEntityType.medicationEvent:
          isDeletion
              ? events.remove(id)
              : events[id] = <String, dynamic>{
                  ...mutation.payload,
                  'id': id,
                  'client_updated_at': mutation.clientUpdatedAt
                      .toIso8601String(),
                };
        case SyncEntityType.motionSession:
          // Local truth lives in MotionSessionHistory, which already holds
          // the record before its mutation is queued; nothing to re-apply.
          break;
      }
    }
    List<String> ids(Iterable<String> keys) => <String>[
      for (final key in keys) key.startsWith(noId) ? '' : key,
    ];
    final logRows = logs.values.toList();
    final scheduleRows = schedules.values.toList();
    log
      ..clear()
      ..addAll(logRows);
    logIDs
      ..clear()
      ..addAll(ids(logs.keys));
    schedule
      ..clear()
      ..addAll(scheduleRows);
    scheduleIDs
      ..clear()
      ..addAll(ids(schedules.keys));
    _practice.recoverySessions
      ..clear()
      ..addAll(sessions.values);
    medicationEvents
      ..clear()
      ..addAll(events.values);

    if (log.length > 1) {
      final order = List<int>.generate(log.length, (index) => index)
        ..sort((a, b) {
          final dateA = parseLogTimestamp(SymptomRow(log[a]).time);
          final dateB = parseLogTimestamp(SymptomRow(log[b]).time);
          if (dateA == null && dateB == null) return a.compareTo(b);
          if (dateA == null) return 1;
          if (dateB == null) return -1;
          return dateB.compareTo(dateA);
        });
      sortLog(order);
    }
    _practice.exerNum = _practice.totalRecoverySessions;
    invalidateAnalytics();
  }

  /// Forgets every record of this person.
  void clear() {
    log.clear();
    logIDs.clear();
    schedule.clear();
    scheduleIDs.clear();
    medicationEvents.clear();
  }
}
