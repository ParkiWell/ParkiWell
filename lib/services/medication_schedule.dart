/// What the schedule of a medication was at each moment, and how it changes.
///
/// A dose belongs to the schedule that applied at its time. Without that, a new
/// time asks again for a dose that is recorded, and a new medication is overdue
/// for the morning before it was added.
library;

import 'package:flutter/foundation.dart' show listEquals, setEquals;

import 'medication_reminder_service.dart';
import 'record_rows.dart';

/// When new days or times start to apply, for a person who has recorded a dose
/// today.
enum NewTimesStart { today, tomorrow }

/// How long before a change a dose can be scheduled and still be asked for. A
/// dose that is due now then appears for a medication that was just added.
const Duration scheduleLead = Duration(hours: 1);

/// The schedule of one medication, read from its [MedicationRow].
class MedicationSchedule {
  MedicationSchedule._(this._periods, this.knownSince);

  factory MedicationSchedule.read(MedicationRow row) {
    final periods = <_Period>[];
    var from = row.startsAt;
    void add(DateTime? until, String days, String times) {
      if (from != null && until != null && !until.isAfter(from!)) return;
      periods.add(_Period(from, until, days, times));
      from = until;
    }

    final earlier = row.earlier;
    for (final item in earlier) {
      // A change that was to begin later ends with the medication.
      add(_earliest(item.until, row.endsAt), item.days, item.times);
    }
    // A row of an early version can end before its days.
    add(row.endsAt, row.length > 2 ? row.days : 'Everyday', row.times);
    return MedicationSchedule._(
      periods,
      row.startsAt ?? earlier.firstOrNull?.until,
    );
  }

  /// Oldest first, without gaps between them.
  final List<_Period> _periods;

  /// Since when the app knows which doses were scheduled. Null for a medication
  /// of an earlier version whose schedule has not changed since.
  final DateTime? knownSince;

  /// The scheduled times on [day], or none on a day off. When the clocks go
  /// forward, 2:30 AM and 3:30 AM are one moment, and one record cannot belong
  /// to two doses, so the set holds it once.
  Set<DateTime> slotsOn(DateTime day) => {
    for (final period in _periods)
      ...period.slotsOn(day).where(period.includes),
  };

  /// The times on [day] for which a person can record a dose.
  ///
  /// These are the ones of [slotsOn], and all times of the schedule at the end of
  /// the day. For a day before the first schedule, that one counts. The app never
  /// asked for a dose from before it knew the medication, and the person may have
  /// taken it.
  Set<DateTime> slotsToRecordOn(DateTime day) {
    final end = DateTime(day.year, day.month, day.day + 1);
    return {
      ...slotsOn(day),
      ...?_periods
          .where((period) => !(period.until?.isBefore(end) ?? false))
          .firstOrNull
          ?.slotsOn(day),
    };
  }

  /// Whether [day] is a day of the first schedule and has no dose, because its
  /// times had passed when the schedule began.
  bool beganAfterTimesOn(DateTime day) {
    if (_periods.length != 1) return false;
    final from = _periods.single.from;
    if (from == null) return false;
    final times = _periods.single.slotsOn(day);
    return times.isNotEmpty &&
        times.every(from.isAfter) &&
        slotsOn(day).isEmpty;
  }

  /// Whether [day] has a dose without a set time. The schedule at the end of
  /// the day decides, so a change adds no second dose to the day it is made.
  bool hasAnytimeOn(DateTime day) {
    final end = DateTime(day.year, day.month, day.day + 1);
    return _periods.any(
      (period) =>
          period.times.isEmpty &&
          period.weekdays.contains(day.weekday) &&
          (period.from?.isBefore(end) ?? true) &&
          !(period.until?.isBefore(end) ?? false),
    );
  }

  /// Whether a dose that was recorded for [at] was on the schedule. [slot] is
  /// null for a dose without a scheduled time.
  bool planned(DateTime at, DateTime? slot) {
    if (slot == null) return hasAnytimeOn(at);
    // Making a local date is slow on iOS, so the dates of a day are made only
    // for a time that the schedule does not have. It can be one that the clocks
    // skipped, which is stored as the hour after it.
    final minute = slot.hour * 60 + slot.minute;
    final then = _periods.where(
      (period) =>
          period.weekdays.contains(slot.weekday) && period.includes(slot),
    );
    return then.any((period) => period.times.contains(minute)) ||
        (then.isNotEmpty && slotsOn(at).contains(slot));
  }
}

class _Period {
  _Period(this.from, this.until, String days, String times)
    : weekdays = MedicationReminderService.weekdaysFromScheduleText(days),
      times = _minutesOf(times);

  final DateTime? from;
  final DateTime? until;
  final Set<int> weekdays;

  /// Minutes after midnight, in order and without repeats.
  final List<int> times;

  bool includes(DateTime slot) =>
      !(from?.isAfter(slot) ?? false) && (until?.isAfter(slot) ?? true);

  /// The times on [day], whether or not the schedule applies then.
  Iterable<DateTime> slotsOn(DateTime day) => [
    if (weekdays.contains(day.weekday))
      for (final minute in times)
        DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60),
  ];
}

List<int> _minutesOf(String times) => {
  for (final time in MedicationReminderService.doseTimesFromText(times))
    time.hour * 60 + time.minute,
}.toList()..sort();

/// Whether two texts of days and two of times mean the same schedule.
bool isSameSchedule(
  ({String days, String times}) a,
  ({String days, String times}) b,
) {
  final first = MedicationReminderService.weekdaysFromScheduleText(a.days);
  final second = MedicationReminderService.weekdaysFromScheduleText(b.days);
  return listEquals(_minutesOf(a.times), _minutesOf(b.times)) &&
      setEquals(first, second) &&
      // Free text of an early version names no weekday.
      (first.isNotEmpty || a.days.trim() == b.days.trim());
}

/// Whether [schedule] has a dose at the weekday and the clock time of [slot].
bool hasTimeInSchedule(({String days, String times}) schedule, DateTime slot) =>
    MedicationReminderService.weekdaysFromScheduleText(
      schedule.days,
    ).contains(slot.weekday) &&
    _minutesOf(schedule.times).contains(slot.hour * 60 + slot.minute);

/// Whether [times] has a time of day.
bool hasSetTimes(String times) => _minutesOf(times).isNotEmpty;

/// How close two "taken" records of one medication can be before the app asks
/// whether both are meant: half of the shortest time between its doses, and an
/// hour at most.
Duration repeatWindowOf(String times) {
  final minutes = _minutesOf(times);
  var shortest = 2 * Duration.minutesPerHour;
  if (minutes.length > 1) {
    for (final (index, minute) in minutes.indexed) {
      final next = index + 1 < minutes.length
          ? minutes[index + 1]
          : minutes.first + Duration.minutesPerDay;
      if (next - minute < shortest) shortest = next - minute;
    }
  }
  return Duration(minutes: shortest ~/ 2);
}

/// The first moment for which a schedule with [times] that is entered at [now]
/// may ask.
///
/// Without set times a dose belongs to a whole day, so shortly after midnight
/// the schedule does not reach back to the day before. [lastRecorded] is the
/// scheduled time of the last dose recorded today. A dose up to there has its
/// record, so the new schedule starts after it.
DateTime scheduleStart(
  DateTime now, {
  required String times,
  DateTime? lastRecorded,
}) {
  final hourAgo = now.subtract(scheduleLead);
  final midnight = DateTime(now.year, now.month, now.day);
  final lead = _minutesOf(times).isEmpty && hourAgo.isBefore(midnight)
      ? midnight
      : hourAgo;
  final after = lastRecorded?.add(const Duration(minutes: 1));
  return after != null && after.isAfter(lead) ? after : lead;
}

/// When new [days] and [times] of [row] start to apply, for a person who has
/// recorded no dose on the day of [now].
///
/// They apply to the whole day, so that a time that was moved leaves one open
/// dose. A change that gives the day more doses applies from an hour before
/// [now], because nobody planned the earlier ones.
DateTime unrecordedChangeStart(
  MedicationRow row,
  DateTime now, {
  required String days,
  required String times,
}) {
  final midnight = DateTime(now.year, now.month, now.day);
  final before = MedicationSchedule.read(row);
  final after = MedicationSchedule._([_Period(null, null, days, times)], null);
  int dosesOf(MedicationSchedule schedule) =>
      schedule.slotsOn(midnight).length +
      (schedule.hasAnytimeOn(midnight) ? 1 : 0);
  final hourAgo = now.subtract(scheduleLead);
  return dosesOf(after) > dosesOf(before) && hourAgo.isAfter(midnight)
      ? hourAgo
      : midnight;
}

/// The account stores at most 10,000 characters for a medication and refuses a
/// longer record. This many changes fit also with a dose every hour.
const int _maximumEarlier = 20;

DateTime _earliest(DateTime a, DateTime? b) =>
    b == null || a.isBefore(b) ? a : b;

MedicationRow _withDates(
  MedicationRow row, {
  required DateTime? startsAt,
  required List<EarlierSchedule> earlier,
  required DateTime? endsAt,
}) => MedicationRow.of(
  name: row.name,
  details: row.details,
  days: row.days,
  times: row.times,
  startsAt: startsAt,
  earlier: earlier,
  endsAt: endsAt,
);

/// [row] with the schedules in [past] before its own. Those that never applied
/// are left out, and neighbors that say the same become one.
MedicationRow _withPast(
  MedicationRow row,
  List<EarlierSchedule> past, {
  required DateTime? endsAt,
}) {
  bool isSame(EarlierSchedule item, String days, String times) =>
      isSameSchedule(
        (days: item.days, times: item.times),
        (days: days, times: times),
      );
  var startsAt = row.startsAt;
  final earlier = <EarlierSchedule>[];
  for (final item in past) {
    final since = earlier.lastOrNull?.until ?? startsAt;
    if (since != null && !item.until.isAfter(since)) continue;
    if (earlier.isNotEmpty && isSame(earlier.last, item.days, item.times)) {
      earlier.removeLast();
    }
    earlier.add(item);
  }
  if (earlier.isNotEmpty && isSame(earlier.last, row.days, row.times)) {
    earlier.removeLast();
  }
  if (earlier.length > _maximumEarlier) {
    earlier.removeRange(0, earlier.length - _maximumEarlier);
    // Nothing is known about the time before the oldest one that is left.
    startsAt = null;
  }
  return _withDates(row, startsAt: startsAt, earlier: earlier, endsAt: endsAt);
}

/// [row] with the values of the form. The doses from [from] on follow the new
/// days and times, and the ones before it keep the old ones.
MedicationRow changedMedication(
  MedicationRow row, {
  required String name,
  required String details,
  required String days,
  required String times,
  required DateTime from,
}) {
  final edited = _withDates(
    MedicationRow.of(name: name, details: details, days: days, times: times),
    startsAt: row.startsAt,
    earlier: row.earlier,
    endsAt: row.endsAt,
  );
  if (isSameSchedule(
    (days: row.days, times: row.times),
    (days: days, times: times),
  )) {
    return edited;
  }
  final until = _earliest(from, row.endsAt);
  return _withPast(edited, [
    for (final item in row.earlier)
      (until: _earliest(item.until, until), days: item.days, times: item.times),
    (until: until, days: row.days, times: row.times),
  ], endsAt: row.endsAt);
}

/// Whether the dates of [row] say more about the past than those of [other],
/// when both are the same medication that was entered on two devices.
///
/// The dates of one are kept as a whole. A mix of both could describe a schedule
/// that nobody had. A medication without a start is older than the app can tell,
/// so a known start does not replace it.
bool reachesFurtherBack(MedicationRow row, MedicationRow other) {
  final start = row.startsAt;
  final otherStart = other.startsAt;
  if (start == null && otherStart == null) {
    return row.earlier.length > other.earlier.length;
  }
  return start != null && otherStart != null && start.isBefore(otherStart);
}

/// [row] after the person stopped the medication at [now]. One that is already
/// stopped, for example on another device, keeps its end.
MedicationRow stoppedMedication(MedicationRow row, DateTime now) =>
    row.isStopped
    ? row
    : _withDates(
        row,
        startsAt: row.startsAt,
        earlier: row.earlier,
        endsAt: now,
      );

/// [row] after the person started a stopped medication again at [now]. The
/// days in between stay without doses. Shortly after the stop there are none,
/// and the medication is again what it was.
MedicationRow restartedMedication(MedicationRow row, DateTime now) {
  final endsAt = row.endsAt;
  if (endsAt == null) return row;
  if (!now.subtract(scheduleLead).isAfter(endsAt)) {
    return _withDates(
      row,
      startsAt: row.startsAt,
      earlier: row.earlier,
      endsAt: null,
    );
  }
  return _withPast(row, [
    for (final item in row.earlier)
      (
        until: _earliest(item.until, endsAt),
        days: item.days,
        times: item.times,
      ),
    (until: endsAt, days: row.days, times: row.times),
    (until: scheduleStart(now, times: row.times), days: '', times: ''),
  ], endsAt: null);
}
