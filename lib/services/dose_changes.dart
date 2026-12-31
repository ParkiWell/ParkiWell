/// The words of a change to a dose record: what the person says, what became
/// of it, and what is needed to take it back.
library;

/// What a person says about a dose.
enum DoseMark {
  taken('taken'),
  skipped('skipped'),

  /// No answer. The backend stores a cleared record with this status.
  open('scheduled');

  const DoseMark(this.status);

  final String status;

  static DoseMark of(Object? status) => switch (status) {
    'taken' => taken,
    'skipped' => skipped,
    _ => open,
  };
}

/// What became of one requested change to a dose record.
enum DoseResult {
  saved,

  /// The dose already has a record, or the record already says this.
  alreadyRecorded,

  /// Another record of the medication has almost the same time, so this is most
  /// likely the same one entered twice.
  recordedNearby,

  /// The medication is already recorded as taken near this time. It can be the
  /// same dose or one more, so the person has to say which. The same call with
  /// `isConfirmed` records it.
  needsConfirmation,
  futureTime,
  notSaved,

  /// The medication or the record does not exist any more.
  gone,

  /// Only for an undo: the record has a newer change, which is kept.
  changedSince,
}

/// A saved change to one record, with everything needed to take it back.
class DoseChange {
  final String eventId;

  /// The record as it was before. Null when the change created it.
  final Map<String, dynamic>? before;

  /// Version of the record that the change produced.
  final DateTime version;

  const DoseChange({
    required this.eventId,
    required this.before,
    required this.version,
  });
}

/// The dose that is already recorded as taken: when, and what tells its
/// medication from another one with the same name. The details are empty when
/// the name is enough.
typedef TakenNearby = ({DateTime at, String details});

/// The outcome of a change. [takenNearby] is there for
/// [DoseResult.needsConfirmation].
typedef DoseWrite = ({
  DoseResult result,
  DoseChange? change,
  TakenNearby? takenNearby,
});

/// Two doses of a medication without set times that are closer together than this
/// are most likely one dose entered twice. The time is short because some
/// medications are taken several times a day without a schedule.
const Duration doseRepeatWindow = Duration(minutes: 10);

/// Whether [time] can be a time of a medication schedule.
///
/// The `scheduled_at` field holds the scheduled time of a dose. A dose outside
/// the schedule has none, so the field holds the moment it was taken, which is
/// never a whole minute. A record therefore keeps its scheduled time after the
/// schedule changes, without a look at the current schedule.
bool isScheduledTime(DateTime time) =>
    time.second == 0 && time.millisecond == 0 && time.microsecond == 0;

/// The `scheduled_at` value for a dose without a scheduled time. See
/// [isScheduledTime].
///
/// It is [time], or noon when the dose belongs to another [day]. The record then
/// stays on that day.
DateTime unscheduledDoseTime(DateTime time, {DateTime? day}) {
  final at = day == null || isSameDay(day, time)
      ? time
      : DateTime(day.year, day.month, day.day, 12);
  return isScheduledTime(at) ? at.add(const Duration(milliseconds: 1)) : at;
}

/// Whether both are on one day of the calendar.
bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Whether a record without a scheduled time stays on the day of [scheduled]
/// when it gets another time taken.
///
/// A dose that was skipped, or [taken] on another day than its own, was recorded
/// for that day. The day would be open again without it. Any other record is on
/// the day on which the dose was taken, and it moves with that time.
bool keepsItsDay({required DateTime scheduled, required DateTime? taken}) =>
    taken == null || !isSameDay(taken, scheduled);

/// The field with the date and time on the clock of the person when the dose
/// was scheduled, such as "2026-12-23T22:00:00.000". It has no time zone.
///
/// `scheduled_at` is a moment, and a trip moves that moment to another time of
/// day. This field keeps the 10:00 PM dose the 10:00 PM dose. Events from
/// earlier versions do not have it, and neither do rows of an account whose
/// database has no column for it.
const String scheduledLocalField = 'scheduled_local';

/// The value of [scheduledLocalField] for the local [time].
String localDoseTime(DateTime time) => time.toLocal().toIso8601String();

/// Reads a stored date, or returns null for one that is absent or unreadable.
///
/// Many dates are absent. `DateTime.tryParse` throws and catches an exception
/// for those, which is slow for a long history.
DateTime? readMoment(Object? value) {
  final text = value?.toString() ?? '';
  return text.isEmpty ? null : DateTime.tryParse(text);
}

/// The scheduled time and the time taken of a stored event, on the clock that
/// the person used, and the real [moment] of the scheduled time. Null for an
/// event without a readable time.
({DateTime moment, DateTime scheduled, DateTime? taken})? readDoseTimes(
  Map<String, dynamic> event,
) {
  final moment = readMoment(event['scheduled_at'])?.toLocal();
  if (moment == null) return null;
  final taken = readMoment(event['taken_at'])?.toLocal();
  final local = readMoment(event[scheduledLocalField]);
  final asWritten = (moment: moment, scheduled: moment, taken: taken);
  if (local == null || local.isUtc) return asWritten;
  final shift = local.difference(moment);
  // No two time zones are further apart than 26 hours, so a larger difference
  // is damage. No difference at all is the usual case.
  if (shift == Duration.zero || shift.abs() > const Duration(hours: 26)) {
    return asWritten;
  }
  // An hour that occurs twice when the clocks go back reads as its first one.
  if (localDoseTime(moment) == localDoseTime(local)) return asWritten;
  return (moment: moment, scheduled: local, taken: taken?.add(shift));
}

/// How far apart the real moments of one scheduled dose can be.
///
/// A dose keeps its time of day on a trip, so its moment moves with the time
/// zone. Noon in Tokyo and noon in Los Angeles are 17 hours apart, and a person
/// who takes both has taken two doses.
const Duration _oneDoseSpan = Duration(hours: 12);

/// Whether two events of a medication with the same local time are one dose.
/// [first] and [second] are the real moments of that time.
bool isOneDose(DateTime first, DateTime second) =>
    first.difference(second).abs() <= _oneDoseSpan;

/// Whether an event for the local time [slot], whose real moment is [moment],
/// is the one of that dose here.
///
/// On a day before the one of [now] the local time decides alone, so a trip
/// opens no dose of the past.
bool isDoseOfSlot(DateTime moment, DateTime slot, {required DateTime now}) =>
    slot.isBefore(DateTime(now.year, now.month, now.day)) ||
    slot.difference(moment) <= _oneDoseSpan;

/// Whether two names mean one medication. The same medication has another id
/// after it was deleted and added again, or restored beside itself.
bool isSameMedicationName(String a, String b) =>
    a.trim().toLowerCase() == b.trim().toLowerCase();

/// The moment in [field] of the stored [event], or null when it cannot be read.
DateTime? doseTime(Map<String, dynamic> event, String field) =>
    readMoment(event[field]);

/// The fields of a dose record that the account stores.
Map<String, dynamic> storedDoseFields(Map<String, dynamic> event) => {
  for (final field in const [
    'id',
    'schedule_id',
    'medication_name',
    'scheduled_at',
    'taken_at',
    'status',
  ])
    field: event[field],
  // A database without this column ignores it.
  scheduledLocalField: ?event[scheduledLocalField],
};

/// Whether the version stamp [first] is newer than [second]. A record without
/// a readable stamp counts as the oldest.
bool isNewerVersion(Object? first, Object? second) {
  final a = readMoment(first);
  final b = readMoment(second);
  return a != null && (b == null || a.isAfter(b));
}

/// The rows of [loaded] with the local time that this device [held] for the
/// same event, when the account returned none.
List<Map<String, dynamic>> keepLocalDoseTimes(
  Iterable<Map<String, dynamic>> loaded,
  Iterable<Map<String, dynamic>> held,
) {
  final known = {
    for (final event in held)
      if (event[scheduledLocalField] != null) event['id']: event,
  };
  DateTime? moment(Map<String, dynamic>? event) =>
      readMoment(event?['scheduled_at']);
  return [
    for (final row in loaded)
      {
        ...row,
        // A different moment means that another device changed the event.
        if (row[scheduledLocalField] == null &&
            (moment(
                  row,
                )?.isAtSameMomentAs(moment(known[row['id']]) ?? DateTime(0)) ??
                false))
          scheduledLocalField: known[row['id']]![scheduledLocalField],
      },
  ];
}
