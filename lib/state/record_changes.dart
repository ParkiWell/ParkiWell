import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:uuid/uuid.dart';

import 'change_queue.dart';
import 'health_records.dart';
import 'practice_log.dart';
import 'record_sync.dart';

/// Records, changes, and deletes symptoms, medications, doses, and practice
/// sessions.
///
/// Each change of a symptom, a medication, or a dose enters the queue first,
/// and then memory and the cache. A list can be replaced while the queue is
/// written, so a position in it is looked up only after that.
class RecordChanges {
  RecordChanges({
    required HealthRecords records,
    required PracticeLog practice,
    required ChangeQueue queue,
    required RecordSync sync,
    required void Function() notify,
  }) : _records = records,
       _practice = practice,
       _queue = queue,
       _sync = sync,
       _notify = notify;

  final HealthRecords _records;
  final PracticeLog _practice;
  final ChangeQueue _queue;
  final RecordSync _sync;
  final void Function() _notify;
  final AppLogger _logger = AppLogger();
  final Uuid _uuid = const Uuid();

  /// Save a new log entry
  Future<bool> saveLog(String time, String symptom, String severity) async {
    try {
      final logId = _uuid.v4();
      final payload = <String, dynamic>{
        'time': time,
        'symptom': symptom,
        'severity': severity,
      };

      await _queue.add(
        entityType: SyncEntityType.log,
        entityId: logId,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );

      final entry = SymptomRow.of(
        time: time,
        symptom: symptom,
        severity: severity,
      );
      // An account that was loaded while the queue was written has already
      // added the entry from it.
      final index = _records.logIDs.indexOf(logId);
      if (index < 0) {
        _records.log.add(entry);
        _records.logIDs.add(logId);
      } else {
        _records.log[index] = entry;
      }
      _records.sortTime();
      _records.invalidateAnalytics();
      await _sync.persist();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(_sync.syncPendingMutations());
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error saving log', e, stackTrace);
      return false;
    }
  }

  /// Update an existing log entry
  /// ID-addressed so a background reload or re-sort between the moment the
  /// UI captured the entry and the moment the user confirms can never edit
  /// a different medical record.
  Future<bool> updateLogEntryById(
    String logId,
    String time,
    String symptom,
    String severity,
  ) async {
    try {
      if (!_records.logIDs.contains(logId)) return false;

      final payload = <String, dynamic>{
        'time': time,
        'symptom': symptom,
        'severity': severity,
      };

      await _queue.add(
        entityType: SyncEntityType.log,
        entityId: logId,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );

      // The list can change while the queue is written.
      final index = _records.logIDs.indexOf(logId);
      if (index >= 0) {
        _records.log[index] = SymptomRow.of(
          time: time,
          symptom: symptom,
          severity: severity,
        );
        _records.sortTime();
      }
      _records.invalidateAnalytics();
      await _sync.persist();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(_sync.syncPendingMutations());
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error updating log', e, stackTrace);
      return false;
    }
  }

  /// Delete a log entry by its stable ID (see [updateLogEntryById]).
  Future<bool> deleteLogById(String logId) async {
    try {
      if (!_records.logIDs.contains(logId)) return false;

      await _queue.add(
        entityType: SyncEntityType.log,
        entityId: logId,
        operation: SyncMutationOperation.delete,
      );

      // The list can change while the queue is written.
      final index = _records.logIDs.indexOf(logId);
      if (index >= 0) {
        _records.log.removeAt(index);
        _records.logIDs.removeAt(index);
      }
      _records.invalidateAnalytics();
      await _sync.persist();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(_sync.syncPendingMutations());
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting log', e, stackTrace);
      return false;
    }
  }

  /// Save a new schedule entry
  Future<bool> saveSchedule(
    String medName,
    String details,
    String days, {
    String doseTimes = '',
  }) async {
    try {
      final scheduleId = _uuid.v4();
      final payload = <String, dynamic>{
        'name': medName,
        'details': details,
        'days': days,
        'times': doseTimes,
      };

      await _queue.add(
        entityType: SyncEntityType.schedule,
        entityId: scheduleId,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );

      final row = MedicationRow.of(
        name: medName,
        details: details,
        days: days,
        times: doseTimes,
      );
      // An account that was loaded while the queue was written has already
      // added the medication from it.
      final index = _records.scheduleIDs.indexOf(scheduleId);
      if (index < 0) {
        _records.schedule.add(row);
        _records.scheduleIDs.add(scheduleId);
      } else {
        _records.schedule[index] = row;
      }
      _records.invalidateAnalytics();
      unawaited(_sync.syncMedicationReminders());
      await _sync.persist();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(_sync.syncPendingMutations());
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error saving schedule', e, stackTrace);
      return false;
    }
  }

  /// Update an existing schedule entry by its stable ID
  /// (see [updateLogEntryById] for why identity beats position).
  Future<bool> updateScheduleEntryById(
    String scheduleId,
    String medName,
    String details,
    String days, {
    String doseTimes = '',
  }) async {
    try {
      if (!_records.scheduleIDs.contains(scheduleId)) return false;

      final payload = <String, dynamic>{
        'name': medName,
        'details': details,
        'days': days,
        'times': doseTimes,
      };

      await _queue.add(
        entityType: SyncEntityType.schedule,
        entityId: scheduleId,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );

      // The list can be reloaded while the queue is written.
      final index = _records.scheduleIDs.indexOf(scheduleId);
      if (index >= 0) {
        _records.schedule[index] = MedicationRow.of(
          name: medName,
          details: details,
          days: days,
          times: doseTimes,
        );
      }
      _records.invalidateAnalytics();
      unawaited(_sync.syncMedicationReminders());
      await _sync.persist();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(_sync.syncPendingMutations());
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error updating schedule', e, stackTrace);
      return false;
    }
  }

  /// Delete a schedule entry by its stable ID (see [updateLogEntryById]).
  Future<bool> deleteScheduleEntryById(String scheduleId) async {
    try {
      if (!_records.scheduleIDs.contains(scheduleId)) return false;

      await _queue.add(
        entityType: SyncEntityType.schedule,
        entityId: scheduleId,
        operation: SyncMutationOperation.delete,
      );

      // The list can be reloaded while the queue is written.
      final index = _records.scheduleIDs.indexOf(scheduleId);
      if (index >= 0) {
        _records.schedule.removeAt(index);
        _records.scheduleIDs.removeAt(index);
      }
      _records.invalidateAnalytics();
      unawaited(_sync.syncMedicationReminders());
      await _sync.persist();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(_sync.syncPendingMutations());
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting schedule', e, stackTrace);
      return false;
    }
  }

  /// Doses that are being saved. A second tap finds its dose here before the
  /// first one has reached the list of records.
  final Set<String> _dosesInFlight = {};

  Future<DoseWrite> _guardDose(
    String key,
    Future<DoseWrite> Function() write,
  ) async {
    if (!_dosesInFlight.add(key)) {
      return (result: DoseResult.alreadyRecorded, change: null);
    }
    try {
      return await write();
    } catch (e, stackTrace) {
      _logger.error('Error saving a dose record', e, stackTrace);
      return (result: DoseResult.notSaved, change: null);
    } finally {
      _dosesInFlight.remove(key);
    }
  }

  Map<String, dynamic>? _doseEventById(String eventId) => _records
      .medicationEvents
      .where((event) => event['id']?.toString() == eventId)
      .firstOrNull;

  /// The newest event of [scheduleId] for the local time [scheduledAt]. Two can
  /// exist after changes on two devices.
  Map<String, dynamic>? _doseEventAt(String scheduleId, DateTime scheduledAt) {
    Map<String, dynamic>? newest;
    for (final event in _records.medicationEvents) {
      if (event['schedule_id']?.toString() != scheduleId) continue;
      final at = readDoseTimes(event)?.scheduled;
      if (at == null || !at.isAtSameMomentAs(scheduledAt)) continue;
      if (isNewerVersion(
        newest?['client_updated_at'],
        event['client_updated_at'],
      )) {
        continue;
      }
      newest = event;
    }
    return newest;
  }

  bool _hasDoseNear(String scheduleId, DateTime time, DoseMark mark) {
    final field = mark == DoseMark.taken ? 'taken_at' : 'scheduled_at';
    return _records.medicationEvents.any((event) {
      if (event['schedule_id']?.toString() != scheduleId) return false;
      if (event['status'] != mark.status) return false;
      final at = doseTime(event, field);
      return at != null && at.difference(time).abs() < doseRepeatWindow;
    });
  }

  /// Queues [event] for the account, then puts it in the list of records.
  /// Throws when the queue cannot be written, and changes nothing then.
  Future<DoseWrite> _writeDoseEvent(
    Map<String, dynamic> event, {
    required Map<String, dynamic>? before,
  }) async {
    final id = event['id'].toString();
    final version = _queue.nextTimestamp();
    await _queue.engine.enqueue(
      mutationId: _uuid.v4(),
      entityType: SyncEntityType.medicationEvent,
      entityId: id,
      operation: SyncMutationOperation.upsert,
      payload: event,
      clientUpdatedAt: version,
    );
    final saved = {...event, 'client_updated_at': version.toIso8601String()};
    // The records can be reloaded while the queue is written, so the position
    // is looked up only now.
    final index = _records.medicationEvents.indexWhere(
      (item) => item['id']?.toString() == id,
    );
    if (index < 0) {
      _records.medicationEvents.add(saved);
    } else {
      _records.medicationEvents[index] = saved;
    }
    _records.invalidateAnalytics();
    await _sync.persist();
    // The queue on the device keeps the change safe, so the button does not
    // wait for the network.
    unawaited(_sync.syncPendingMutations());
    _notify();
    return (
      result: DoseResult.saved,
      change: DoseChange(eventId: id, before: before, version: version),
    );
  }

  /// Records a dose that has no record yet.
  ///
  /// [slot] is its scheduled time. Without one, the dose is outside the
  /// schedule and becomes a record of its own. [takenAt] is [now] unless the
  /// person gave another time. An existing record is never changed: see
  /// [changeDose].
  Future<DoseWrite> recordDose(
    String scheduleId, {
    required DoseMark mark,
    required DateTime now,
    DateTime? slot,
    DateTime? takenAt,
  }) => _guardDose('$scheduleId@$slot', () async {
    final index = _records.scheduleIDs.indexOf(scheduleId);
    if (index < 0) return (result: DoseResult.gone, change: null);
    final time = takenAt ?? now;
    if (time.isAfter(now)) {
      return (result: DoseResult.futureTime, change: null);
    }
    if (slot == null && _hasDoseNear(scheduleId, time, mark)) {
      return (result: DoseResult.recordedNearby, change: null);
    }
    final scheduledAt = slot ?? unscheduledDoseTime(time);
    final cleared = _doseEventAt(scheduleId, scheduledAt);
    if (cleared != null && DoseMark.of(cleared['status']) != DoseMark.open) {
      return (result: DoseResult.alreadyRecorded, change: null);
    }
    return _writeDoseEvent({
      'id': cleared?['id'] ?? _uuid.v4(),
      'schedule_id': scheduleId,
      'medication_name': MedicationRow(_records.schedule[index]).name,
      'scheduled_at': scheduledAt.toUtc().toIso8601String(),
      scheduledLocalField: localDoseTime(scheduledAt),
      'taken_at': mark == DoseMark.taken
          ? time.toUtc().toIso8601String()
          : null,
      'status': mark.status,
    }, before: cleared == null ? null : storedDoseFields(cleared));
  });

  /// Changes the record [eventId], or clears it with [DoseMark.open].
  ///
  /// The scheduled time and the name stay as they were recorded, also when the
  /// medication has a different schedule by now.
  Future<DoseWrite> changeDose(
    String eventId, {
    required DoseMark mark,
    required DateTime now,
    DateTime? takenAt,
  }) => _guardDose(eventId, () async {
    final event = _doseEventById(eventId);
    final times = event == null ? null : readDoseTimes(event);
    if (event == null ||
        times == null ||
        DoseMark.of(event['status']) == DoseMark.open) {
      return (result: DoseResult.gone, change: null);
    }
    final time = takenAt ?? now;
    if (time.isAfter(now)) {
      return (result: DoseResult.futureTime, change: null);
    }
    final taken = mark == DoseMark.taken;
    final known = times.taken;
    if (event['status'] == mark.status &&
        (!taken || (known != null && known.isAtSameMomentAs(time)))) {
      return (result: DoseResult.alreadyRecorded, change: null);
    }
    var identity = times.scheduled;
    if (taken && !isScheduledTime(identity)) {
      identity = unscheduledDoseTime(time);
      // Two events at one moment count as one dose, so this record would hide
      // the other one.
      final other = _doseEventAt(event['schedule_id'].toString(), identity);
      if (other != null &&
          other['id'] != event['id'] &&
          DoseMark.of(other['status']) != DoseMark.open) {
        return (result: DoseResult.recordedNearby, change: null);
      }
    }
    final before = storedDoseFields(event);
    return _writeDoseEvent({
      ...before,
      // Both fields use the clock on which the person gives the time taken.
      if (taken) ...{
        'scheduled_at': identity.toUtc().toIso8601String(),
        scheduledLocalField: localDoseTime(identity),
      },
      'taken_at': taken ? time.toUtc().toIso8601String() : null,
      'status': mark.status,
    }, before: before);
  });

  /// Whether the record still is what [change] made it.
  bool isLatestDoseChange(DoseChange change) {
    final event = _doseEventById(change.eventId);
    final version = event == null ? null : doseTime(event, 'client_updated_at');
    return version != null && version.isAtSameMomentAs(change.version);
  }

  /// Puts a record back to what it was before [change]. A record that the
  /// change created is cleared. A newer change to the record is kept.
  Future<DoseWrite> undoDose(DoseChange change) =>
      _guardDose(change.eventId, () async {
        final event = _doseEventById(change.eventId);
        if (event == null) return (result: DoseResult.gone, change: null);
        if (!isLatestDoseChange(change)) {
          return (result: DoseResult.changedSince, change: null);
        }
        final current = storedDoseFields(event);
        return _writeDoseEvent(
          change.before ??
              {...current, 'taken_at': null, 'status': DoseMark.open.status},
          before: current,
        );
      });

  void setTherapyGoals({
    required int weeklySpeech,
    required int weeklyPhysical,
  }) {
    _practice.weeklySpeechExerciseGoal = weeklySpeech.clamp(0, 99).toInt();
    _practice.weeklyPhysicalExerciseGoal = weeklyPhysical.clamp(0, 99).toInt();
    _records.invalidateAnalytics();
    _sync.persist();
    _notify();
  }

  Future<int> recordPhysicalExerciseSession(
    String videoId, {
    DateTime? completedAt,
  }) {
    return _recordRecoverySession(
      PracticeLog.recoveryTypePhysical,
      videoId,
      completedAt: completedAt,
    );
  }

  Future<int> recordSpeechExerciseSession(
    String videoId, {
    DateTime? completedAt,
  }) {
    return _recordRecoverySession(
      PracticeLog.recoveryTypeSpeech,
      videoId,
      completedAt: completedAt,
    );
  }

  /// Log a completed motion coach session as a physical recovery session.
  ///
  /// Only the fact of completion, the routine identity, and the time are
  /// recorded here; scores and per-movement evidence stay in the coach's
  /// local-only history.
  Future<void> recordMotionCoachSession({
    required String routineId,
    required String title,
    DateTime? completedAt,
    String? recordId,
  }) async {
    final trimmedRoutineId = routineId.trim();
    final trimmedTitle = title.trim();
    if (trimmedRoutineId.isEmpty || trimmedTitle.isEmpty) {
      _logger.warning('Dropped motion session with blank identity');
      return;
    }

    final completionTime = (completedAt ?? DateTime.now()).toLocal();
    if (completionTime.isAfter(
      DateTime.now().add(const Duration(minutes: 1)),
    )) {
      _logger.warning(
        'Dropped motion session with future completion time $completionTime',
      );
      return;
    }

    // schema.sql caps recovery_sessions.video_id at 32 chars. Routine ids
    // that fit stay readable; longer ones (every single-exercise routine)
    // become a stable digest so the id remains unique and deterministic
    // instead of being truncated into colliding prefixes.
    String videoId = '${PracticeLog.motionSessionIdPrefix}$trimmedRoutineId';
    if (videoId.length > 32) {
      final String digest = sha256
          .convert(utf8.encode(trimmedRoutineId))
          .toString();
      videoId =
          '${PracticeLog.motionSessionIdPrefix}h:${digest.substring(0, 22)}';
    }
    final String sessionId =
        recordId != null && Uuid.isValidUUID(fromString: recordId)
        ? recordId
        : _uuid.v4();
    if (_practice.recoverySessions.any((entry) => entry['id'] == sessionId)) {
      return;
    }
    final session = <String, dynamic>{
      'id': sessionId,
      'type': PracticeLog.recoveryTypePhysical,
      'video_id': videoId,
      'title': trimmedTitle,
      'completed_at': completionTime.toUtc().toIso8601String(),
    };
    _practice.recoverySessions.add(session);
    _practice.exerNum = _practice.totalRecoverySessions;
    _records.invalidateAnalytics();
    _notify();

    try {
      await _queue.add(
        entityType: SyncEntityType.recoverySession,
        entityId: session['id']!.toString(),
        operation: SyncMutationOperation.upsert,
        payload: session,
      );
      await _sync.persist();
      unawaited(_sync.syncPendingMutations());
    } catch (error) {
      _practice.recoverySessions.removeWhere(
        (entry) => entry['id']?.toString() == session['id']?.toString(),
      );
      _practice.exerNum = _practice.totalRecoverySessions;
      _records.invalidateAnalytics();
      _notify();
      rethrow;
    }
  }

  Future<int> _recordRecoverySession(
    String type,
    String videoId, {
    DateTime? completedAt,
  }) async {
    final normalized = _practice.normalizeYouTubeVideoId(videoId);
    if (normalized == null) return 0;

    final completionTime = (completedAt ?? DateTime.now()).toLocal();
    if (completionTime.isAfter(
      DateTime.now().add(const Duration(minutes: 1)),
    )) {
      return 0;
    }

    final title = type == PracticeLog.recoveryTypeSpeech
        ? _practice.speeches[normalized]?.first ?? 'Speech session'
        : _practice.exercises[normalized]?.first ?? 'Movement session';
    final session = <String, dynamic>{
      'id': _uuid.v4(),
      'type': type,
      'video_id': normalized,
      'title': title,
      'completed_at': completionTime.toUtc().toIso8601String(),
    };
    _practice.recoverySessions.add(session);
    _practice.exerNum = _practice.totalRecoverySessions;
    _records.invalidateAnalytics();
    _notify();

    try {
      await _queue.add(
        entityType: SyncEntityType.recoverySession,
        entityId: session['id']!.toString(),
        operation: SyncMutationOperation.upsert,
        payload: session,
      );
      await _sync.persist();
      unawaited(_sync.syncPendingMutations());
      return _practice.recoverySessionCountForVideo(type, normalized);
    } catch (error) {
      _practice.recoverySessions.removeWhere(
        (entry) => entry['id']?.toString() == session['id']?.toString(),
      );
      _practice.exerNum = _practice.totalRecoverySessions;
      _records.invalidateAnalytics();
      _notify();
      rethrow;
    }
  }

  Future<bool> deleteRecoverySessionById(String id) async {
    final trimmedId = id.trim();
    if (trimmedId.isEmpty) return false;

    bool isIt(Map<String, dynamic> session) =>
        session['id']?.toString() == trimmedId;
    if (!_practice.recoverySessions.any(isIt)) return false;

    await _queue.add(
      entityType: SyncEntityType.recoverySession,
      entityId: trimmedId,
      operation: SyncMutationOperation.delete,
    );
    // The list can have changed while the queue was written.
    _practice.recoverySessions.removeWhere(isIt);
    _practice.exerNum = _practice.totalRecoverySessions;
    _records.invalidateAnalytics();
    await _sync.persist();
    unawaited(_sync.syncPendingMutations());
    _notify();
    return true;
  }
}
