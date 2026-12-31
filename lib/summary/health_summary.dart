/// The content of a health summary: counts and records of one period.
///
/// It is plain data, so it can go to another isolate, and the PDF, the preview,
/// and the CSV file all read the same values.
library;

import '../services/dose_changes.dart' show isSameMedicationName;
import '../services/medication_schedule.dart' show MedicationSchedule;
import '../services/record_rows.dart' show MedicationRow;
import '../services/saved_symptom.dart' show otherNotes;
import '../services/severity.dart';
import '../services/today_plan.dart';
import '../utils/date_words.dart';
import '../utils/words.dart' show counted;

/// The groups of the choices, in their order.
enum SummaryGroup {
  personal('Personal information'),
  symptoms('Symptoms'),
  medications('Medications'),
  practice('Practice'),
  detail('Level of detail');

  const SummaryGroup(this.label);
  final String label;

  Iterable<SummaryPart> get parts =>
      SummaryPart.values.where((part) => part.group == this);
}

/// What a person can include, in the order of the choices. The parts that are off
/// at first hold personal details or belong to fewer appointments.
enum SummaryPart {
  name('Your name', SummaryGroup.personal),
  symptoms('Symptom entries', SummaryGroup.symptoms, isOnAtFirst: true),
  notes('Notes', SummaryGroup.symptoms),
  schedules('Medication list', SummaryGroup.medications, isOnAtFirst: true),
  doses('Dose records', SummaryGroup.medications, isOnAtFirst: true),
  practice('Practice sessions', SummaryGroup.practice, isOnAtFirst: true),
  results('Motion Coach results', SummaryGroup.practice),
  entries('Individual dates and times', SummaryGroup.detail, isOnAtFirst: true);

  const SummaryPart(this.label, this.group, {this.isOnAtFirst = false});
  final String label;
  final SummaryGroup group;
  final bool isOnAtFirst;
}

/// The first and the last day of a summary, each at midnight.
class SummaryPeriod {
  const SummaryPeriod(this.from, this.to);

  /// [days] days that end with the day of [now].
  factory SummaryPeriod.lastDays(int days, DateTime now) => SummaryPeriod(
    DateTime(now.year, now.month, now.day - days + 1),
    DateTime(now.year, now.month, now.day),
  );

  /// The day after the same date [months] months ago, up to the day of [now].
  factory SummaryPeriod.lastMonths(int months, DateTime now) {
    final month = DateTime(now.year, now.month - months);
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    final day = now.day < lastDay ? now.day : lastDay;
    return SummaryPeriod(
      DateTime(month.year, month.month, day + 1),
      DateTime(now.year, now.month, now.day),
    );
  }

  final DateTime from;
  final DateTime to;

  DateTime get end => DateTime(to.year, to.month, to.day + 1);
  int get days => daysFrom(from, to) + 1;
  bool get isOneMonth => isOneYear && from.month == to.month;
  bool get isOneYear => from.year == to.year;
  bool contains(DateTime at) => !at.isBefore(from) && at.isBefore(end);

  /// "December 1 to December 30, 2026".
  String get label {
    if (from == to) return longDate(to);
    return isOneYear
        ? '${monthAndDay(from)} to ${longDate(to)}'
        : '${longDate(from)} to ${longDate(to)}';
  }
}

/// "December 30".
String monthAndDay(DateTime day) =>
    '${logMonthNames[day.month - 1]} ${day.day}';

/// "December 30, 2026".
String longDate(DateTime day) => '${monthAndDay(day)}, ${day.year}';

/// "Dec 30, 2026".
String shortDateWithYear(DateTime day) =>
    '${logMonthNames[day.month - 1].substring(0, 3)} ${day.day}, ${day.year}';

class SummarySymptom {
  const SummarySymptom({
    required this.at,
    required this.name,
    required this.severity,
    this.note,
  });

  final DateTime at;

  /// Null for an entry of an earlier version that is only a note.
  final String? name;
  final Severity severity;
  final String? note;

  String get label => name ?? otherNotes;

  /// Symptoms with the same time were recorded together.
  bool isTogetherWith(SummarySymptom other) => at == other.at;

  SummarySymptom get withoutNote => note == null
      ? this
      : SummarySymptom(at: at, name: name, severity: severity);
}

class SymptomCount {
  SymptomCount(this.name, {required this.isSymptom});
  final String name;

  /// False for the entries that are only a note.
  final bool isSymptom;
  int entries = 0;
  final Set<DateTime> _days = {};
  int get days => _days.length;

  final Map<SeverityLevel, int> _levels = {};
  int _inOwnWords = 0;
  int _unrated = 0;

  int at(SeverityLevel level) => _levels[level] ?? 0;
  int get inOwnWords => _inOwnWords;
  int get unrated => _unrated;

  /// "2 mild, 3 moderate, 1 in own words, 1 without a rating", the mildest first.
  /// Without any rating, it is "2 entries without a rating".
  String get severities {
    if (entries == 0) return 'no entries';
    // A count and its words stay on one line.
    String whole(String part) => part.replaceAll(' ', '\u00A0');
    return [
      for (final level in SeverityLevel.values)
        if (_levels[level] case final count?) whole('$count ${level.phrase}'),
      if (_inOwnWords > 0) whole('$_inOwnWords in own words'),
      if (_unrated == entries)
        '${counted(_unrated, 'entry', 'entries')} without a rating'
      else if (_unrated > 0)
        '${whole('$_unrated without')} a rating',
    ].join(', ');
  }

  void add(SummarySymptom entry) {
    entries += 1;
    _days.add(dayOf(entry.at));
    switch (entry.severity) {
      case StandardSeverity(:final level):
        _levels[level] = (_levels[level] ?? 0) + 1;
      case OwnWords():
        _inOwnWords += 1;
      case NotRated():
        _unrated += 1;
    }
  }
}

DateTime dayOf(DateTime at) => DateTime(at.year, at.month, at.day);

/// How a dose relates to the schedule of its day.
enum DosePlan {
  /// It has a set time, or it is for any time of the day.
  scheduled,

  /// It was taken beside the scheduled ones.
  unscheduled,

  /// The medication is taken when it is needed.
  asNeeded,

  /// ParkiWell had no schedule for the day.
  unknown,
}

/// One dose that is recorded, or that was scheduled and has no record.
class SummaryDose {
  const SummaryDose(
    this.day,
    this.minute,
    this.state,
    this.takenAt, {
    this.plan = DosePlan.scheduled,
  });

  final DateTime day;

  /// The scheduled time in minutes after midnight. Null for a dose without one.
  final int? minute;
  final DoseState state;
  final DateTime? takenAt;
  final DosePlan plan;
}

class MedicationDoses {
  MedicationDoses(this.name, {this.details = ''});

  /// The newest name.
  final String name;

  /// The other names with which doses of the period were recorded. A person can
  /// also have used the entry for another medication before.
  final Set<String> earlierNames = {};

  /// The strength and instructions as they are now, or null for a medication
  /// that was deleted. They can have changed since a dose was recorded.
  final String? details;

  /// Whether another medication has the same name.
  bool isRepeated = false;

  String get _ownDetails =>
      isRepeated ? details ?? 'deleted from ParkiWell' : '';

  /// The strength to show with the name. Null without one, and when the name or
  /// its other notes already have it.
  String? get strength {
    final own = isRepeated ? null : strengthOf(details ?? '');
    return own == null || name.toLowerCase().contains(own.toLowerCase())
        ? null
        : own;
  }

  /// The name, with what tells it from another one, for a narrow column.
  String get shortLabel => _withNotes([_ownDetails]);

  /// The name with its strength and its earlier names, such as "Levodopa (25-100
  /// mg)".
  String get label => _withNotes([
    _ownDetails,
    ?strength,
    if (earlierNames.isNotEmpty)
      'earlier ${earlierNames.length == 1 ? 'name' : 'names'}: '
          '${earlierNames.join(', ')}',
  ]);

  String _withNotes(List<String> notes) {
    final said = notes.where((note) => note.isNotEmpty).join(', ');
    return said.isEmpty ? name : '$name ($said)';
  }

  /// In the order of the days.
  final List<SummaryDose> doses = [];

  int count(DoseState state) =>
      doses.where((dose) => dose.state == state).length;

  int get recordedCount => count(DoseState.taken) + count(DoseState.skipped);

  bool get isDeleted => details == null;

  /// Whether a day of the period has a schedule that ParkiWell does not know. An
  /// early version did not store since when a schedule applies.
  bool hasUnknownDays = false;

  /// Whether nobody can say how many doses have no record. The schedule of a
  /// deleted medication is gone.
  bool get isScheduleUnknown => isDeleted || hasUnknownDays;

  /// Whether the medication was added after the first day of the period.
  bool isAddedLate = false;

  /// Without a scheduled dose in the period, there is none that could be without
  /// a record.
  bool get hasScheduledDoses =>
      doses.any((dose) => dose.plan == DosePlan.scheduled);

  bool get isAsNeeded => doses.every((dose) => dose.plan == DosePlan.asNeeded);
}

const String _release = 'ER|CR|XR|SR|IR|LA|XL';

/// "25-100 mg", "ER 50-200 mg", "25 mg/100 mg", or "10 mg/24 h".
final RegExp _amount = () {
  const unit = 'mg|mcg|[\u00B5\u03BC]g|g|IU|units?|%';
  return RegExp(
    '(?:(?:$_release)\\s+)?'
    '\\d[\\d.,/-]*\\s?(?:$unit)'
    '(?:\\s?[/+-]\\s?(?:\\d[\\d.,]*\\s?)?(?:$unit|ml|hours?|hr|h|day))*',
    caseSensitive: false,
  );
}();

/// The "ER" of "50-200 mg ER".
final RegExp _releaseAfter = RegExp('\\s(?:$_release)\\b');

/// "25/100", a common way to write a medication with two ingredients. Other
/// numbers without a unit can be anything, such as minutes or tablets.
final RegExp _pair = RegExp(r'[1-9]\d{1,2}(?:\.\d+)?(?:[/-][1-9]\d{1,2})+');
final RegExp _end = RegExp(r'\s*(?:[,;(\n]|$)');

/// What follows an amount that is only a part of what the person means, such as
/// "/kg" or " or 50-200".
final RegExp _goesOn = RegExp(
  r'[a-z\d]|\s*[/+]|\s*-\s*\d|\s(?:to|or|and)\s\d',
  caseSensitive: false,
);

/// Whether the first two numbers of [text] can be a range, as in "5-10 mg". The
/// amounts of two ingredients are further apart, as in "25-100 mg".
bool _isRange(String text) {
  final numbers = [
    for (final number in RegExp(r'\d[\d.,]*').allMatches(text))
      double.tryParse(
            number[0]!
                .replaceAll(RegExp(r',(?=\d{3})'), '')
                .replaceAll(',', '.'),
          ) ??
          double.nan,
  ];
  if (numbers.length < 2) return false;
  final [first, second, ...] = numbers;
  // A number that cannot be read is a range as well.
  return !(first >= second * 4 || second >= first * 4);
}

/// The strength at the start of [details], as the person typed it. Null when they
/// start with something else, and in every case of doubt, because a doctor reads
/// the strength beside the name. One further on can be part of an instruction,
/// such as "no more than 4000 mg a day".
String? strengthOf(String details) {
  final text = details.trimLeft();
  final amount = _amount.matchAsPrefix(text);
  if (amount == null) {
    final pair = _pair.matchAsPrefix(text);
    return pair == null ||
            _end.matchAsPrefix(text, pair.end) == null ||
            _isRange(pair[0]!)
        ? null
        : pair[0];
  }
  final end = _releaseAfter.matchAsPrefix(text, amount.end)?.end ?? amount.end;
  final isDoubtful =
      _goesOn.matchAsPrefix(text, end) != null ||
      // The dose of another time of the day, for example.
      _amount.hasMatch(text.substring(end)) ||
      // "25 mg/50 mg" has two ingredients all the same.
      (!amount[0]!.contains('/') && _isRange(amount[0]!));
  return isDoubtful ? null : text.substring(0, end);
}

typedef ScheduleLine = ({String name, String details, List<String> schedules});

typedef SummarySession = ({DateTime at, String title, String kind});

/// One exercise of a Motion Coach session.
class SummaryResult {
  const SummaryResult({
    required this.at,
    required this.title,
    required this.repetitions,
    this.isDateKnown = true,
    this.score,
    this.ranges = const [],
    this.measuring = '',
  });

  final DateTime at;

  /// False for a video from the library, whose [at] is the time when it was
  /// added.
  final bool isDateKnown;
  final String title;
  final int repetitions;
  final int? score;

  /// The range of motion of each measured repetition, in degrees. The camera can
  /// measure fewer repetitions than it counts.
  final List<double> ranges;

  /// How the ranges were measured. Only results with the same value here can be
  /// compared.
  final String measuring;
}

class HealthSummary {
  const HealthSummary({
    required this.period,
    required this.createdAt,
    required this.is24Hour,
    this.name,
    this.symptoms,
    this.undatedSymptoms = 0,
    this.includesNotes = false,
    this.medications,
    this.schedules,
    this.sessions,
    this.results,
    this.listsEntries = true,
    this.mayBeIncomplete = false,
  });

  final SummaryPeriod period;
  final DateTime createdAt;
  final bool is24Hour;
  final String? name;

  /// Oldest first. Null without any, and when the person left the section out.
  /// The other lists are the same.
  final List<SummarySymptom>? symptoms;

  /// Symptom entries whose time cannot be read, so nobody knows whether they
  /// belong to the period.
  final int undatedSymptoms;
  final bool includesNotes;
  final List<MedicationDoses>? medications;

  final List<ScheduleLine>? schedules;
  final List<SummarySession>? sessions;
  final List<SummaryResult>? results;
  final bool listsEntries;

  /// Whether the app knows of records that it could not read.
  final bool mayBeIncomplete;

  bool get isEmpty => [
    symptoms,
    medications,
    schedules,
    sessions,
    results,
  ].every((items) => items?.isEmpty ?? true);

  String clock(DateTime time) => clockText(time, is24Hour: is24Hour);

  /// The same summary with only the [parts] that the person chose. What they
  /// left out is not in it, so no file that is made from it can hold it.
  HealthSummary only(Set<SummaryPart> parts) {
    List<T>? when<T>(SummaryPart part, List<T>? items) =>
        parts.contains(part) && (items?.isNotEmpty ?? false) ? items : null;
    final hasNotes = parts.contains(SummaryPart.notes);
    return HealthSummary(
      period: period,
      createdAt: createdAt,
      is24Hour: is24Hour,
      name: parts.contains(SummaryPart.name) ? name : null,
      symptoms: when(
        SummaryPart.symptoms,
        hasNotes
            ? symptoms
            : symptoms?.map((entry) => entry.withoutNote).toList(),
      ),
      undatedSymptoms: parts.contains(SummaryPart.symptoms)
          ? undatedSymptoms
          : 0,
      includesNotes: hasNotes && parts.contains(SummaryPart.symptoms),
      medications: when(SummaryPart.doses, medications),
      schedules: when(SummaryPart.schedules, schedules),
      sessions: when(SummaryPart.practice, sessions),
      results: when(SummaryPart.results, results),
      listsEntries: parts.contains(SummaryPart.entries),
      mayBeIncomplete: mayBeIncomplete,
    );
  }
}

/// Counts each symptom, the most frequent one first. The entries that are only
/// a note come last.
List<SymptomCount> countSymptoms(Iterable<SummarySymptom> entries) {
  final counts = <String?, SymptomCount>{};
  for (final entry in entries) {
    (counts[entry.name] ??= SymptomCount(
      entry.label,
      isSymptom: entry.name != null,
    )).add(entry);
  }
  return counts.values.toList()..sort((a, b) {
    if (a.isSymptom != b.isSymptom) return a.isSymptom ? -1 : 1;
    final byCount = b.entries.compareTo(a.entries);
    return byCount != 0 ? byCount : a.name.compareTo(b.name);
  });
}

/// Reads the doses of [period] with the schedule that applied on each day.
///
/// A medication that was renamed stays one, with its newest name. Two medications
/// can share a name, such as two strengths of one drug, and their details then
/// tell them apart.
///
/// A medication without a recorded dose in the period is left out. A person can
/// enter one for its reminders alone, and a row of doses without a record would
/// then read as if none had been taken.
List<MedicationDoses> readDoses({
  required List<List<String>> schedule,
  required List<String> scheduleIds,
  required DoseLog log,
  required SummaryPeriod period,
  required DateTime now,
}) {
  final rows = {
    for (final (index, id) in scheduleIds.indexed)
      if (index < schedule.length) id: MedicationRow(schedule[index]),
  };
  final schedules = {
    for (final MapEntry(:key, :value) in rows.entries)
      key: MedicationSchedule.read(value),
  };
  DosePlan planOf(PlannedDose dose, DateTime day) {
    if (dose.slot != null) return DosePlan.scheduled;
    if (dose.isUnscheduled) return DosePlan.unscheduled;
    if (schedules[dose.scheduleId]?.hasAnytimeOn(day) ?? false) {
      return DosePlan.scheduled;
    }
    return rows[dose.scheduleId]?.isAsNeeded ?? false
        ? DosePlan.asNeeded
        : DosePlan.unknown;
  }

  final days = doseDays(
    schedule: schedule,
    scheduleIds: scheduleIds,
    doses: log,
    first: period.from,
    count: period.days,
    now: now,
  );

  // The last record of a deleted medication has its newest name.
  final names = <String, String>{};
  for (final day in days) {
    for (final dose in day.doses) {
      if (dose.record?.name?.trim() case final name? when name.isNotEmpty) {
        names[dose.scheduleId] = name;
      }
    }
  }
  for (final MapEntry(:key, :value) in rows.entries) {
    if (value.name.trim() case final name when name.isNotEmpty) {
      names[key] = name;
    }
  }

  final secondDay = DateTime(
    period.from.year,
    period.from.month,
    period.from.day + 1,
  );
  final unknown = {for (final day in days) ...day.unknown};
  final found = <(String, String?), MedicationDoses>{};
  for (final day in days) {
    for (final dose in day.doses) {
      final id = dose.scheduleId;
      final name = names[id] ?? 'Medication';
      final slot = dose.slot;
      final row = rows[id];
      final details = row?.details.trim();
      final item = found[(name.toLowerCase(), details)] ??= MedicationDoses(
        name,
        details: details,
      );
      if (unknown.contains(id)) item.hasUnknownDays = true;
      if (row?.startsAt?.isAfter(secondDay) ?? false) item.isAddedLate = true;
      if (dose.record?.name?.trim() case final recorded?
          when recorded.isNotEmpty && !isSameMedicationName(recorded, name)) {
        item.earlierNames.add(recorded);
      }
      item.doses.add(
        SummaryDose(
          day.day,
          slot == null ? null : slot.hour * 60 + slot.minute,
          day.stateOf(dose, now),
          dose.record?.takenAt,
          plan: planOf(dose, day.day),
        ),
      );
    }
  }
  final used = [
    for (final item in found.values)
      if (item.recordedCount > 0) item,
  ];
  for (final item in used) {
    item.isRepeated =
        used
            .where((other) => isSameMedicationName(other.name, item.name))
            .length >
        1;
  }
  return used
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
}
