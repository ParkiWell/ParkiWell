import 'dart:async';

import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/dose_log.dart';
import 'package:parkiwell/services/medication_schedule.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/services/practice_week.dart' show motionVideoId;
import 'package:parkiwell/services/record_rows.dart';
import 'package:uuid/uuid.dart';

import 'change_queue.dart';
import 'health_records.dart';
import 'practice_log.dart';
import 'record_sync.dart';

/// A finished practice video, and how often it has been done now.
typedef SavedPractice = ({String id, int count});

/// What a form saves when the record can have changed while it was open.
///
/// [edited] has the fields of the form now and [opened] the ones it began with.
/// A field that the person left alone comes from [current], so that a change of
/// another device to it stays. In a field that both changed, the person who is
/// here decides.
List<String> keepOtherChanges(
  List<String> edited, {
  required List<String> opened,
  required List<String> current,
}) => <String>[
  for (final (index, value) in edited.indexed)
    value == opened[index] && index < current.length ? current[index] : value,
];

/// Records, changes, and deletes symptoms, medications, doses, and practice
/// sessions.
///
/// Each change enters the queue first, and then memory and the cache. A list
/// can be replaced while the queue is written, so a position in it is looked up
/// only after that.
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

  /// Ends each change of a record, once the queue and the lists in memory have
  /// it.
  ///
  /// The queue on this device keeps the change safe, so the person does not
  /// wait for the network. The screens are told last and once. A frame in the
  /// middle would delay the write, and could show a change that is not stored.
  Future<void> _stored({bool changesMedications = false}) async {
    _records.invalidateAnalytics();
    if (changesMedications) unawaited(_sync.syncMedicationReminders());
    await _sync.persist();
    unawaited(_sync.syncPendingMutations());
    _notify();
  }

  /// Saves symptom entries that were logged together, under the ids that the
  /// caller chose: all of them, or none when it returns false.
  ///
  /// An entry that exists is replaced, so a retry with the same ids adds nothing
  /// twice. The id of a deleted entry cannot be used again, because the account
  /// keeps it as deleted. Entries belong together when they have the same time:
  /// see `groupByTime`.
  Future<bool> saveLogs(Map<String, SymptomRow> entries) async {
    try {
      await _queue.addAll([
        for (final MapEntry(key: id, value: row) in entries.entries)
          _queue.upsert(SyncEntityType.log, id, {
            'time': row.time,
            'symptom': row.symptom,
            'severity': row.severity,
          }),
      ]);
      for (final MapEntry(key: id, value: row) in entries.entries) {
        // The list can change while the queue is written, and an account that
        // was loaded meanwhile has already added a new entry from it.
        final index = _records.logIDs.indexOf(id);
        if (index < 0) {
          _records.log.add(row);
          _records.logIDs.add(id);
        } else {
          _records.log[index] = row;
        }
      }
      _records.sortTime();
      await _stored();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error saving symptom entries', e, stackTrace);
      return false;
    }
  }

  /// Deletes the entries with these [ids]: all that are still here, or none when
  /// it returns false. It is also false when all of them are gone already.
  Future<bool> deleteLogs(Set<String> ids) async {
    try {
      final here = ids.where(_records.logIDs.contains).toList();
      if (here.isEmpty) return false;
      await _queue.addAll([
        for (final id in here) _queue.deletion(SyncEntityType.log, id),
      ]);
      for (final id in here) {
        // The list can change while the queue is written.
        final index = _records.logIDs.indexOf(id);
        if (index < 0) continue;
        _records.log.removeAt(index);
        _records.logIDs.removeAt(index);
      }
      await _stored();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting symptom entries', e, stackTrace);
      return false;
    }
  }

  /// Saves a new symptom entry. Returns its id, or null when it was not saved.
  Future<String?> saveLog(String time, String symptom, String severity) async {
    final id = _uuid.v4();
    final entry = SymptomRow.of(
      time: time,
      symptom: symptom,
      severity: severity,
    );
    return await saveLogs({id: entry}) ? id : null;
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
  ) async =>
      _records.logIDs.contains(logId) &&
      await saveLogs({
        logId: SymptomRow.of(time: time, symptom: symptom, severity: severity),
      });

  /// Delete a log entry by its stable ID (see [updateLogEntryById]).
  Future<bool> deleteLogById(String logId) => deleteLogs({logId});

  /// Adds a medication. Returns its id, or null when it was not saved.
  ///
  /// Its doses count from an hour before [now] on, so that one that is due
  /// appears and the earlier ones of the day do not. A caller that can try again
  /// passes its own [id], so that no try adds a second one.
  Future<String?> saveSchedule(
    String medName,
    String details,
    String days, {
    String doseTimes = '',
    String? id,
    DateTime? now,
  }) async {
    final newId = id ?? _uuid.v4();
    final at = now ?? DateTime.now();
    final row = MedicationRow.of(
      name: medName,
      details: details,
      days: days,
      times: doseTimes,
      startsAt: scheduleStart(
        at,
        times: doseTimes,
        lastRecorded: _lastOfFormer(medName, at),
      ),
    );
    return await _writeSchedule(newId, (_) => row, isNew: true) ? newId : null;
  }

  /// The scheduled time of the last dose recorded on the day of [now] in
  /// [records].
  static DateTime? _lastRecorded(Iterable<DoseRecord> records, DateTime now) {
    DateTime? last;
    for (final record in records) {
      final at = record.scheduledAt;
      if (at.year != now.year || at.month != now.month || at.day != now.day) {
        continue;
      }
      if (last == null || at.isAfter(last)) last = at;
    }
    return last;
  }

  /// The last dose of today of a medication named [name] that was deleted or
  /// stopped. The one that is added now then takes its place.
  DateTime? _lastOfFormer(String name, DateTime now) {
    final inUse = {
      for (final (index, id) in _records.scheduleIDs.indexed)
        if (index < _records.schedule.length &&
            !MedicationRow(_records.schedule[index]).isStopped)
          id,
    };
    return _lastRecorded([
      for (final dose in _records.doses.all)
        if (!inUse.contains(dose.scheduleId) &&
            isSameMedicationName(dose.name, name))
          dose.record,
    ], now);
  }

  /// Whether the person has to say when new days or times start. That is when
  /// they differ from the present ones and a dose of today is recorded.
  bool asksWhenTimesStart(
    String scheduleId, {
    required String days,
    required String doseTimes,
    DateTime? now,
  }) {
    final index = _records.scheduleIDs.indexOf(scheduleId);
    if (index < 0) return false;
    final at = now ?? DateTime.now();
    final row = MedicationRow(_records.schedule[index]);
    return !row.isStopped &&
        !isSameSchedule(
          (days: row.days, times: row.times),
          (days: days, times: doseTimes),
        ) &&
        _lastRecorded(_records.doses.of(scheduleId), at) != null;
  }

  /// Changes a medication. It is found by its stable ID, see
  /// [updateLogEntryById].
  ///
  /// When a dose of today is recorded, [start] decides from when new days and
  /// times apply, and see [asksWhenTimesStart]. For the other case, see
  /// [unrecordedChangeStart].
  Future<bool> updateScheduleEntryById(
    String scheduleId,
    String medName,
    String details,
    String days, {
    String doseTimes = '',
    NewTimesStart start = NewTimesStart.tomorrow,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final last = _lastRecorded(_records.doses.of(scheduleId), at);
    return _writeSchedule(
      scheduleId,
      (row) => changedMedication(
        row,
        name: medName,
        details: details,
        days: days,
        times: doseTimes,
        from: last == null
            ? unrecordedChangeStart(row, at, days: days, times: doseTimes)
            : start == NewTimesStart.tomorrow
            ? DateTime(at.year, at.month, at.day + 1)
            : scheduleStart(at, times: doseTimes, lastRecorded: last),
      ),
    );
  }

  /// Ends a medication. It asks for no more doses and sets no reminders, and
  /// its history stays open to corrections.
  Future<bool> stopMedication(String scheduleId, {DateTime? now}) =>
      _writeSchedule(
        scheduleId,
        (row) => stoppedMedication(row, now ?? DateTime.now()),
      );

  /// Takes a stopped medication into use again. The time in between has no
  /// doses.
  Future<bool> restartMedication(String scheduleId, {DateTime? now}) =>
      _writeSchedule(
        scheduleId,
        (row) => restartedMedication(row, now ?? DateTime.now()),
      );

  /// Stores what [change] makes of the medication [scheduleId]. Returns false
  /// when the medication does not exist or cannot be stored.
  Future<bool> _writeSchedule(
    String scheduleId,
    MedicationRow Function(MedicationRow row) change, {
    bool isNew = false,
  }) async {
    try {
      final known = _records.scheduleIDs.indexOf(scheduleId);
      if (known < 0 && !isNew) return false;
      final row = change(
        MedicationRow(known < 0 ? const [] : _records.schedule[known]),
      );

      await _queue.add(
        entityType: SyncEntityType.schedule,
        entityId: scheduleId,
        operation: SyncMutationOperation.upsert,
        payload: row.toPayload(),
      );

      // The list can be reloaded while the queue is written. A new medication
      // can then already be in it.
      final index = _records.scheduleIDs.indexOf(scheduleId);
      if (index >= 0) {
        _records.schedule[index] = row;
      } else if (isNew) {
        _records.schedule.add(row);
        _records.scheduleIDs.add(scheduleId);
      }
      await _stored(changesMedications: true);
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error saving schedule', e, stackTrace);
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
      await _stored(changesMedications: true);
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
      return _refused(DoseResult.alreadyRecorded);
    }
    try {
      return await write();
    } catch (e, stackTrace) {
      _logger.error('Error saving a dose record', e, stackTrace);
      return _refused(DoseResult.notSaved);
    } finally {
      _dosesInFlight.remove(key);
    }
  }

  Map<String, dynamic>? _doseEventById(String eventId) => _records
      .medicationEvents
      .where((event) => event['id']?.toString() == eventId)
      .firstOrNull;

  /// The newest cleared event of [scheduleId] for [scheduledAt] in this time
  /// zone. A new record takes its place.
  Map<String, dynamic>? _clearedEventAt(
    String scheduleId,
    DateTime scheduledAt,
  ) {
    Map<String, dynamic>? newest;
    for (final event in _records.medicationEvents) {
      if (event['schedule_id']?.toString() != scheduleId ||
          DoseMark.of(event['status']) != DoseMark.open) {
        continue;
      }
      final times = readDoseTimes(event);
      if (times == null ||
          !times.scheduled.isAtSameMomentAs(scheduledAt) ||
          !times.moment.isAtSameMomentAs(scheduledAt) ||
          isNewerVersion(
            newest?['client_updated_at'],
            event['client_updated_at'],
          )) {
        continue;
      }
      newest = event;
    }
    return newest;
  }

  static DoseWrite _refused(DoseResult result, {TakenNearby? takenNearby}) =>
      (result: result, change: null, takenNearby: takenNearby);

  /// The refusal of a dose of [scheduleId] near the recorded dose [near].
  DoseWrite _askAbout(RecordedDose near, String scheduleId) {
    final rows = {
      for (final (index, id) in _records.scheduleIDs.indexed)
        if (index < _records.schedule.length)
          id: MedicationRow(_records.schedule[index]),
    };
    final sharesName =
        near.scheduleId != scheduleId ||
        rows.entries.any(
          (row) =>
              row.key != scheduleId &&
              isSameMedicationName(row.value.name, near.name),
        );
    return _refused(
      DoseResult.needsConfirmation,
      takenNearby: (
        at: near.record.takenAt!,
        details: sharesName ? rows[near.scheduleId]?.details.trim() ?? '' : '',
      ),
    );
  }

  bool _isSkippedNear(String scheduleId, DateTime time) =>
      _records.doses.all.any((dose) {
        if (dose.scheduleId != scheduleId || dose.record.taken) return false;
        final moment = dose.moment;
        return moment != null &&
            moment.difference(time).abs() < doseRepeatWindow;
      });

  /// The "taken" record that a dose taken at [time] could repeat, or null when
  /// there is none.
  ///
  /// A medication is the same by its id or by its name, because it can have
  /// been deleted and added again, or restored beside itself. [slot] is the
  /// scheduled time of the dose, which counts under the rule of [isDoseOfSlot],
  /// and [except] has the events that cannot be the other record.
  RecordedDose? _takenNear(
    String scheduleId, {
    required String name,
    required DateTime time,
    required DateTime? slot,
    required DateTime now,
    required Set<String> except,
  }) {
    final window = _repeatWindow(scheduleId, slot);
    bool isNear(DateTime? a, DateTime? b) =>
        a != null && b != null && a.difference(b).abs() <= window;

    RecordedDose? nearest;
    Duration? shortest;
    for (final dose in _records.doses.all) {
      final record = dose.record;
      final moment = dose.moment;
      if (!record.taken || moment == null || except.contains(record.id)) {
        continue;
      }
      if (dose.scheduleId != scheduleId &&
          !isSameMedicationName(dose.name, name)) {
        continue;
      }
      final hasNearSlot =
          slot != null &&
          isNear(record.slot, slot) &&
          isDoseOfSlot(record.scheduledMoment, slot, now: now);
      if (!isNear(moment, time) && !hasNearSlot) continue;
      final distance = moment.difference(time).abs();
      if (shortest == null || distance < shortest) {
        shortest = distance;
        nearest = dose;
      }
    }
    return nearest;
  }

  Duration _repeatWindow(String scheduleId, DateTime? slot) {
    final index = _records.scheduleIDs.indexOf(scheduleId);
    final times = index < 0
        ? ''
        : MedicationRow(_records.schedule[index]).times;
    // Without set times, nothing says how far apart the doses are.
    return slot == null && !hasSetTimes(times)
        ? doseRepeatWindow - const Duration(microseconds: 1)
        : repeatWindowOf(times);
  }

  /// Notes that the dose of [slot] is the one that is already recorded near it,
  /// after the person said so. The app then does not ask for it again.
  ///
  /// The note is an event without an answer that has the time of the other
  /// record. An earlier version of the app reads it as a dose without a record,
  /// and so does this one once the other record is gone.
  ///
  /// Returns null when the other record cannot be this dose: it belongs to
  /// another dose of the schedule, or this one is due long after it. The dose
  /// then stays without a record. [now], [time], [day], and [savedTogether] are
  /// the ones that [recordDose] was asked with.
  Future<DoseWrite?> keepOneDose(
    String scheduleId, {
    required DateTime now,
    required DateTime time,
    DateTime? slot,
    DateTime? day,
    Set<String> savedTogether = const {},
  }) async {
    final index = _records.scheduleIDs.indexOf(scheduleId);
    if (index < 0) return null;
    final row = MedicationRow(_records.schedule[index]);
    final near = _takenNear(
      scheduleId,
      name: row.name,
      time: time,
      slot: slot,
      now: now,
      except: savedTogether,
    );
    final taken = near?.moment;
    if (near == null || taken == null) return null;
    final own = near.record.slot;
    if (near.scheduleId == scheduleId &&
        own != null &&
        hasTimeInSchedule((days: row.days, times: row.times), own)) {
      return null;
    }
    if (slot != null) {
      final window = _repeatWindow(scheduleId, slot);
      final isLater = slot.isAfter(near.record.takenAt!.add(window));
      final isOwnTime = own != null && own.difference(slot).abs() <= window;
      if (isLater && !isOwnTime) return null;
    }
    final isUsed = _records.medicationEvents.any(
      (event) =>
          DoseMark.of(event['status']) == DoseMark.open &&
          (doseTime(event, 'taken_at')?.isAtSameMomentAs(taken) ?? false),
    );
    if (isUsed) return null;

    final scheduledAt = slot ?? unscheduledDoseTime(time, day: day);
    return _guardDose('$scheduleId@$slot', () {
      final cleared = _clearedEventAt(scheduleId, scheduledAt);
      return _writeDoseEvent({
        'id': cleared?['id'] ?? _uuid.v4(),
        'schedule_id': scheduleId,
        'medication_name': row.name,
        'scheduled_at': scheduledAt.toUtc().toIso8601String(),
        scheduledLocalField: localDoseTime(scheduledAt),
        'taken_at': taken.toUtc().toIso8601String(),
        'status': DoseMark.open.status,
      }, before: cleared == null ? null : storedDoseFields(cleared));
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
    await _stored();
    return (
      result: DoseResult.saved,
      change: DoseChange(eventId: id, before: before, version: version),
      takenNearby: null,
    );
  }

  /// Records a dose that has no record yet.
  ///
  /// [slot] is its scheduled time. Without one, the dose becomes a record of its
  /// own, which belongs to [day]. Without a [day] either, it is one more dose and
  /// belongs to the day it was taken on. [takenAt] is [now] unless the person
  /// gave another time. An existing record is never changed: see [changeDose].
  ///
  /// A dose near one that is already recorded as taken needs [isConfirmed].
  /// [savedTogether] has the events of the same answer, which do not count as
  /// already recorded.
  Future<DoseWrite> recordDose(
    String scheduleId, {
    required DoseMark mark,
    required DateTime now,
    DateTime? slot,
    DateTime? day,
    DateTime? takenAt,
    bool isConfirmed = false,
    Set<String> savedTogether = const {},
  }) => _guardDose('$scheduleId@$slot', () async {
    final index = _records.scheduleIDs.indexOf(scheduleId);
    if (index < 0) return _refused(DoseResult.gone);
    final time = takenAt ?? now;
    if (time.isAfter(now)) {
      return _refused(DoseResult.futureTime);
    }
    final name = MedicationRow(_records.schedule[index]).name;
    final scheduledAt = slot ?? unscheduledDoseTime(time, day: day);
    final records = _records.doses.of(scheduleId);
    if (recordOfSlot(scheduledAt, records, now: now) != null) {
      return _refused(DoseResult.alreadyRecorded);
    }
    if (slot == null &&
        mark == DoseMark.skipped &&
        _isSkippedNear(scheduleId, scheduledAt)) {
      return _refused(DoseResult.recordedNearby);
    }
    final cleared = _clearedEventAt(scheduleId, scheduledAt);
    if (mark == DoseMark.taken && !isConfirmed) {
      final near = _takenNear(
        scheduleId,
        name: name,
        time: time,
        slot: slot,
        now: now,
        except: savedTogether,
      );
      if (near != null) return _askAbout(near, scheduleId);
    }
    return _writeDoseEvent({
      'id': cleared?['id'] ?? _uuid.v4(),
      'schedule_id': scheduleId,
      'medication_name': name,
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
  /// medication has a different schedule by now or was deleted. See [keepsItsDay]
  /// for a record without a scheduled time. A change to taken needs
  /// [isConfirmed] as in [recordDose].
  Future<DoseWrite> changeDose(
    String eventId, {
    required DoseMark mark,
    required DateTime now,
    DateTime? takenAt,
    bool isConfirmed = false,
    Set<String> savedTogether = const {},
  }) => _guardDose(eventId, () async {
    final event = _doseEventById(eventId);
    final times = event == null ? null : readDoseTimes(event);
    if (event == null ||
        times == null ||
        DoseMark.of(event['status']) == DoseMark.open) {
      return _refused(DoseResult.gone);
    }
    final time = takenAt ?? now;
    // The same local time as a dose from far away is another dose here. The
    // record therefore stays on its own clock, on which the person corrects the
    // time. Only a dose that is taken now is one of here.
    final isAfar = !isOneDose(times.moment, times.scheduled);
    final isNow = time.isAtSameMomentAs(now);
    final shift = isAfar && !isNow
        ? times.scheduled.difference(times.moment)
        : Duration.zero;
    final moment = time.subtract(shift);
    if (time.isAfter(now) || moment.isAfter(now)) {
      return _refused(DoseResult.futureTime);
    }
    final taken = mark == DoseMark.taken;
    final known = times.taken;
    if (event['status'] == mark.status &&
        (!taken || (known != null && known.isAtSameMomentAs(time)))) {
      return _refused(DoseResult.alreadyRecorded);
    }
    var identity = times.scheduled;
    final isScheduled = isScheduledTime(identity);
    if (taken && (!isScheduled || (isAfar && isNow))) {
      if (!isScheduled &&
          (isSameDay(time, identity) ||
              !keepsItsDay(scheduled: identity, taken: known))) {
        identity = unscheduledDoseTime(time);
      }
      // Two events at one moment count as one dose, so this record would hide
      // the other one.
      final others = _records.doses
          .of(event['schedule_id'].toString())
          .where((record) => record.id != eventId);
      if (recordOfSlot(identity, others, now: now) != null) {
        return _refused(DoseResult.recordedNearby);
      }
    }
    if (taken && known == null && !isConfirmed) {
      final near = _takenNear(
        event['schedule_id'].toString(),
        name: event['medication_name']?.toString() ?? '',
        time: moment,
        slot: isScheduled ? identity : null,
        now: now,
        except: {eventId, ...savedTogether},
      );
      if (near != null) return _askAbout(near, event['schedule_id'].toString());
    }
    final before = storedDoseFields(event);
    return _writeDoseEvent({
      ...before,
      // Both fields use the clock on which the person gives the time taken.
      if (taken) ...{
        'scheduled_at': identity.subtract(shift).toUtc().toIso8601String(),
        scheduledLocalField: localDoseTime(identity),
      },
      'taken_at': taken ? moment.toUtc().toIso8601String() : null,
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
        if (event == null) return _refused(DoseResult.gone);
        if (!isLatestDoseChange(change)) {
          return _refused(DoseResult.changedSince);
        }
        final current = storedDoseFields(event);
        return _writeDoseEvent(
          change.before ??
              {...current, 'taken_at': null, 'status': DoseMark.open.status},
          before: current,
        );
      });

  /// Changes the weekly goals. Returns false when they could not be stored,
  /// and the earlier goals are then back.
  Future<bool> setTherapyGoals({
    required int weeklySpeech,
    required int weeklyPhysical,
  }) async {
    void use(int speech, int physical) {
      _practice.weeklySpeechExerciseGoal = speech.clamp(0, 99);
      _practice.weeklyPhysicalExerciseGoal = physical.clamp(0, 99);
      _records.invalidateAnalytics();
    }

    final speech = _practice.weeklySpeechExerciseGoal;
    final physical = _practice.weeklyPhysicalExerciseGoal;
    use(weeklySpeech, weeklyPhysical);
    await _sync.persist();
    final isStored = !_sync.localPersistenceFailed;
    if (!isStored) use(speech, physical);
    _notify();
    return isStored;
  }

  Future<SavedPractice?> recordPhysicalExerciseSession(
    String videoId, {
    DateTime? completedAt,
  }) {
    return _recordRecoverySession(
      PracticeLog.recoveryTypePhysical,
      videoId,
      completedAt: completedAt,
    );
  }

  Future<SavedPractice?> recordSpeechExerciseSession(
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
      'video_id': motionVideoId(trimmedRoutineId),
      'title': trimmedTitle,
      'completed_at': completionTime.toUtc().toIso8601String(),
    };
    await _addPractice(session);
  }

  /// Records a finished video. Returns null for a video or a time that cannot
  /// be right, and throws when the session could not be stored.
  Future<SavedPractice?> _recordRecoverySession(
    String type,
    String videoId, {
    DateTime? completedAt,
  }) async {
    final normalized = _practice.normalizeYouTubeVideoId(videoId);
    if (normalized == null) return null;

    final completionTime = (completedAt ?? DateTime.now()).toLocal();
    if (completionTime.isAfter(
      DateTime.now().add(const Duration(minutes: 1)),
    )) {
      return null;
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
    await _addPractice(session);
    return (
      id: session['id'] as String,
      count: _practice.recoverySessionCountForVideo(type, normalized),
    );
  }

  Future<void> _addPractice(Map<String, dynamic> session) async {
    final id = session['id'] as String;
    await _queue.add(
      entityType: SyncEntityType.recoverySession,
      entityId: id,
      operation: SyncMutationOperation.upsert,
      payload: session,
    );
    // An account that was loaded while the queue was written has already added
    // the session from it.
    if (!_practice.recoverySessions.any((entry) => entry['id'] == id)) {
      _practice.recoverySessions.add(session);
    }
    _practice.exerNum = _practice.totalRecoverySessions;
    await _stored();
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
    await _stored();
    return true;
  }
}
