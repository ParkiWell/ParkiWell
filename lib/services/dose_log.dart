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
  });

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
  const DoseLog._(this.all, this._events, this._read);

  static const DoseLog empty = DoseLog._([], [], {});

  /// In the order of the stored events.
  final List<RecordedDose> all;
  final List<Map<String, dynamic>> _events;

  /// What each event says. A change puts a new event in the place of the old
  /// one, so an event that is still here says the same.
  final Map<Map<String, dynamic>, _ReadEvent?> _read;

  /// Reads [events]. What [earlier] has read of them is not read again.
  ///
  /// Two events can exist for one dose, for example after a change on two
  /// devices. The newest one is the answer, and any status other than taken or
  /// skipped means that the answer was cleared.
  factory DoseLog.read(
    Iterable<Map<String, dynamic>> events, {
    DoseLog earlier = empty,
  }) {
    final read = Map<Map<String, dynamic>, _ReadEvent?>.identity();
    final newest = <(String, DateTime), _ReadEvent>{};
    for (final event in events) {
      final item = read[event] = earlier._read.containsKey(event)
          ? earlier._read[event]
          : _ReadEvent.of(event);
      if (item == null) continue;
      final key = (item.scheduleId, item.scheduled);
      final other = newest[key];
      if (other?.version case final version?
          when item.version == null || version.isAfter(item.version!)) {
        continue;
      }
      newest[key] = item;
    }
    return DoseLog._(
      [for (final item in newest.values) ?item.dose],
      [...events],
      read,
    );
  }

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
  const _ReadEvent(this.scheduleId, this.scheduled, this.version, this.dose);

  final String scheduleId;
  final DateTime scheduled;
  final DateTime? version;

  /// Null when the answer was cleared.
  final RecordedDose? dose;

  /// Null for an event without a medication or without a readable time.
  static _ReadEvent? of(Map<String, dynamic> event) {
    final id = event['schedule_id']?.toString();
    final times = id == null ? null : readDoseTimes(event);
    if (id == null || times == null) return null;
    final mark = DoseMark.of(event['status']);
    final name = event['medication_name']?.toString();
    return _ReadEvent(
      id,
      times.scheduled,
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
                takenAt: mark == DoseMark.taken ? times.taken : null,
              ),
            ),
    );
  }
}
