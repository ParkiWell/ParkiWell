/// The recorded doses, read out of the stored events.
///
/// Reading an event means several dates, and a history holds thousands of them.
/// `HealthRecords` therefore keeps one [DoseLog] for all screens.
library;

import 'dose_changes.dart';

/// The recorded outcome of one dose.
class DoseRecord {
  /// The id of the stored event. Null only for a record that is not saved.
  final String? id;
  final bool taken;

  /// The scheduled time of the dose, or the moment of the record for a dose
  /// outside the schedule.
  final DateTime scheduledAt;

  final DateTime? _moment;

  /// The real moment of [scheduledAt], which is on the clock of the person. The
  /// two differ after a trip.
  DateTime get scheduledMoment => _moment ?? scheduledAt;

  /// Null for a skipped dose.
  final DateTime? takenAt;

  /// The name of the medication when the dose was recorded.
  final String? name;

  const DoseRecord({
    required this.taken,
    required this.scheduledAt,
    this.id,
    this.name,
    this.takenAt,
    DateTime? scheduledMoment,
  }) : _moment = scheduledMoment;

  /// The time the dose was scheduled for when it was recorded. Null for a dose
  /// outside the schedule.
  DateTime? get slot => isScheduledTime(scheduledAt) ? scheduledAt : null;
}

/// A recorded dose with the medication it belongs to.
///
/// The times of [record] are on the clock that the person used then. After a
/// trip they are not the moment itself, which [moment] has, for comparing with
/// the present: when the dose was taken, or when a skipped one was scheduled.
typedef RecordedDose = ({
  String scheduleId,
  String name,
  DoseRecord record,
  DateTime? moment,
});

/// Every dose that is recorded as taken or skipped.
class DoseLog {
  const DoseLog._(this.all, this._sameDose, this._events, this._read);

  static const DoseLog empty = DoseLog._([], [], [], {});

  /// In the order of the stored events.
  final List<RecordedDose> all;

  /// The notes that a dose is one in [all] with another time or another id. See
  /// `RecordChanges.keepOneDose`.
  final List<_ReadEvent> _sameDose;
  final List<Map<String, dynamic>> _events;

  /// What each event says. A change puts a new event in the place of the old
  /// one, so an event that is still here says the same.
  final Map<Map<String, dynamic>, _ReadEvent?> _read;

  /// Reads [events]. What [earlier] has read of them is not read again.
  ///
  /// Two events can exist for one dose, for example after a change on two
  /// devices. The newest one is the answer, and any status other than taken or
  /// skipped means that the answer was cleared. [isOneDose] tells them from two
  /// doses that have the same local time because of a trip.
  factory DoseLog.read(
    Iterable<Map<String, dynamic>> events, {
    DoseLog earlier = empty,
  }) {
    final read = Map<Map<String, dynamic>, _ReadEvent?>.identity();
    final newest = <(String, DateTime), List<_ReadEvent>>{};
    for (final event in events) {
      final item = read[event] = earlier._read.containsKey(event)
          ? earlier._read[event]
          : _ReadEvent.of(event);
      if (item == null) continue;
      final answers = newest[(item.scheduleId, item.scheduled)] ??= [];
      final index = answers.indexWhere(
        (other) => isOneDose(other.moment, item.moment),
      );
      if (index < 0) {
        answers.add(item);
      } else if (!item.isOlderThan(answers[index])) {
        answers[index] = item;
      }
    }
    final answers = newest.values.expand((items) => items);
    final all = [for (final item in answers) ?item.dose];
    return DoseLog._(
      all,
      [
        for (final item in answers)
          // Once the record it points to is gone or has another time, nobody has
          // said anything about this dose.
          if (item.sameAs case final taken?)
            if (all.any(
              (dose) =>
                  dose.record.taken &&
                  (dose.moment?.isAtSameMomentAs(taken) ?? false) &&
                  (dose.scheduleId == item.scheduleId ||
                      isSameMedicationName(dose.name, item.name)),
            ))
              item,
      ],
      [...events],
      read,
    );
  }

  /// Whether the person said that the dose of [scheduleId] at [slot] is one that
  /// is recorded elsewhere. Without a [slot] it is the dose of [day].
  bool isRecordedElsewhere(
    String scheduleId, {
    DateTime? slot,
    required DateTime day,
    required DateTime now,
  }) => _sameDose.any(
    (item) =>
        item.scheduleId == scheduleId &&
        (slot != null
            ? item.scheduled == slot &&
                  isDoseOfSlot(item.moment, slot, now: now)
            : !isScheduledTime(item.scheduled) && _isOn(item.scheduled, day)),
  );

  /// Whether [scheduleId] has a dose on [day] that is recorded elsewhere.
  bool hasRecordElsewhere(String scheduleId, DateTime day) => _sameDose.any(
    (item) => item.scheduleId == scheduleId && _isOn(item.scheduled, day),
  );

  static bool _isOn(DateTime at, DateTime day) =>
      at.year == day.year && at.month == day.month && at.day == day.day;

  /// Whether this log was read from exactly these [events].
  bool isFrom(List<Map<String, dynamic>> events) {
    if (events.length != _events.length) return false;
    for (var i = 0; i < events.length; i++) {
      if (!identical(events[i], _events[i])) return false;
    }
    return true;
  }

  /// The recorded doses of one medication.
  Iterable<DoseRecord> of(String scheduleId) => [
    for (final dose in all)
      if (dose.scheduleId == scheduleId) dose.record,
  ];
}

class _ReadEvent {
  const _ReadEvent(
    this.scheduleId,
    this.name,
    this.scheduled,
    this.moment,
    this.version,
    this.dose,
    this.sameAs,
  );

  final String scheduleId;
  final String name;
  final DateTime scheduled;

  /// The real moment of [scheduled].
  final DateTime moment;
  final DateTime? version;

  /// Null when the answer was cleared.
  final RecordedDose? dose;

  /// When the dose was taken that this one is the same as. An answer that was
  /// cleared has no time.
  final DateTime? sameAs;

  bool isOlderThan(_ReadEvent other) => switch ((version, other.version)) {
    (_, null) => false,
    (null, _) => true,
    (final own?, final theirs?) => own.isBefore(theirs),
  };

  /// Null for an event without a medication or without a readable time.
  static _ReadEvent? of(Map<String, dynamic> event) {
    final id = event['schedule_id']?.toString();
    final times = id == null ? null : readDoseTimes(event);
    if (id == null || times == null) return null;
    final mark = DoseMark.of(event['status']);
    final name = event['medication_name']?.toString();
    return _ReadEvent(
      id,
      name ?? '',
      times.scheduled,
      times.moment,
      readMoment(event['client_updated_at']),
      mark == DoseMark.open
          ? null
          : (
              scheduleId: id,
              name: name ?? 'Medication',
              moment: readMoment(
                event[mark == DoseMark.taken ? 'taken_at' : 'scheduled_at'],
              ),
              record: DoseRecord(
                id: event['id']?.toString(),
                name: name,
                taken: mark == DoseMark.taken,
                scheduledAt: times.scheduled,
                scheduledMoment: times.moment,
                takenAt: mark == DoseMark.taken ? times.taken : null,
              ),
            ),
      mark == DoseMark.open ? readMoment(event['taken_at']) : null,
    );
  }
}
