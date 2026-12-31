/// Decides which charts the records of a summary support, and what they show.
library;

import 'dart:math' as math;

import '../motion_coach/motion_session_record.dart' show medianOf;
import '../services/severity.dart';
import '../services/today_plan.dart' show DoseState;
import '../utils/date_words.dart';
import '../utils/words.dart';
import 'health_summary.dart';
import 'summary_blocks.dart';

/// More days than this are counted by month, and have no severity plots. The
/// marks of a year would cover each other.
const int _mostDaysByWeek = 98;

/// Fewer marks than this are read faster in a table.
const int _fewestMarks = 3;

/// A range of motion counts for a comparison from this many measured
/// repetitions on, as in the exercise report.
const int _fewestRepetitions = 3;

/// This many plots stand beside each other on a page.
const int mostPlots = 3;

bool countsByMonth(SummaryPeriod period) => period.days > _mostDaysByWeek;

/// The weeks of [period] from Monday to Sunday, or its months. The first and the
/// last one can be shorter. A single day joins the week or the month beside it,
/// because a summary without individual dates also counts these.
List<SummaryPeriod> spansOf(SummaryPeriod period) {
  final byMonth = countsByMonth(period);
  final spans = <SummaryPeriod>[];
  for (var from = period.from; !from.isAfter(period.to);) {
    final next = byMonth
        ? DateTime(from.year, from.month + 1)
        : DateTime(from.year, from.month, from.day + 8 - from.weekday);
    final last = DateTime(next.year, next.month, next.day - 1);
    spans.add(SummaryPeriod(from, last.isAfter(period.to) ? period.to : last));
    from = next;
  }
  if (spans.length > 1 && spans.first.days == 1) {
    spans.replaceRange(0, 2, [SummaryPeriod(spans.first.from, spans[1].to)]);
  }
  if (spans.length > 1 && spans.last.days == 1) {
    final [..., before, last] = spans;
    spans.replaceRange(spans.length - 2, spans.length, [
      SummaryPeriod(before.from, last.to),
    ]);
  }
  return spans;
}

/// "Dec 7 to 13" for a part of [period], or "January 2026" for a whole month.
String spanLabel(SummaryPeriod span, SummaryPeriod period) {
  final byMonth = countsByMonth(period);
  final SummaryPeriod(:from, :to) = span;
  final month = logMonthNames[from.month - 1];
  if (byMonth &&
      from.day == 1 &&
      span.end == DateTime(from.year, from.month + 1)) {
    return '$month ${from.year}';
  }
  final year = byMonth ? ', ${to.year}' : '';
  if (from == to) return '${_shortDay(from)}$year';
  return '${_shortDay(from)} to '
      '${from.month == to.month ? to.day : _shortDay(to)}$year';
}

/// "Dec 7".
String _shortDay(DateTime day) =>
    '${logMonthNames[day.month - 1].substring(0, 3)} ${day.day}';

String _spanTitle(SummaryPeriod period) =>
    countsByMonth(period) ? 'Month' : 'Week';

/// Whether the doses without a record can be counted for all medications.
bool knowsSchedules(List<MedicationDoses> items) =>
    items.every((item) => !item.isScheduleUnknown);

/// The doses of each week or month. Null when only one of them has any. Doses
/// without a record are left out when nobody can count them.
SummaryBars? doseBars(List<MedicationDoses> items, SummaryPeriod period) {
  final series = <({String label, SummaryFill fill, DoseState state})>[
    (label: 'Taken', fill: SummaryFill.solid, state: DoseState.taken),
    (label: 'Skipped', fill: SummaryFill.striped, state: DoseState.skipped),
    if (knowsSchedules(items))
      (
        label: 'Not recorded',
        fill: SummaryFill.empty,
        state: DoseState.notRecorded,
      ),
  ];
  final doses = [for (final item in items) ...item.doses];
  return _bars(period, [
    for (final (:label, :fill, :state) in series)
      (
        label: label,
        fill: fill,
        days: [
          for (final dose in doses)
            if (dose.state == state) dose.day,
        ],
      ),
  ]);
}

/// The sessions of each week or month. Null when there are too few to compare.
SummaryBars? sessionBars(List<SummarySession> items, SummaryPeriod period) =>
    items.length < _fewestMarks
    ? null
    : _bars(period, [
        (
          label: 'Sessions',
          fill: SummaryFill.solid,
          days: [for (final item in items) dayOf(item.at)],
        ),
      ]);

SummaryBars? _bars(
  SummaryPeriod period,
  List<({String label, SummaryFill fill, List<DateTime> days})> series,
) {
  final spans = spansOf(period);
  final rows = [
    for (final span in spans)
      (
        label: spanLabel(span, period),
        values: [
          for (final item in series) item.days.where(span.contains).length,
        ],
      ),
  ];
  final used = rows.where((row) => row.values.any((value) => value > 0));
  if (used.length < 2) return null;
  return SummaryBars(
    rowTitle: _spanTitle(period),
    series: [for (final item in series) (label: item.label, fill: item.fill)],
    rows: rows,
  );
}

/// The severity of the most recorded symptoms over time. [isPartial] tells
/// whether other symptoms would have a plot as well.
({SummaryPlots plots, bool isPartial})? severityPlots(
  List<SummarySymptom> entries,
  SummaryPeriod period,
) {
  if (countsByMonth(period)) return null;
  final found = <SummaryPlot>[];
  for (final count in countSymptoms(entries)) {
    if (!count.isSymptom) continue;
    final rated = [
      for (final entry in entries)
        if (entry.name == count.name)
          if (entry.severity.level case final level?) (at: entry.at, on: level),
    ];
    final days = {for (final entry in rated) dayOf(entry.at)};
    if (days.length < _fewestMarks) continue;
    final ranks = [for (final entry in rated) entry.on.index]..sort();
    final (mildest, worst) = (
      SeverityLevel.values[ranks.first].phrase,
      SeverityLevel.values[ranks.last].phrase,
    );
    found.add(
      SummaryPlot(
        title: count.name,
        levels: [for (final level in SeverityLevel.values) level.label],
        marks: _marks(period, [
          for (final entry in rated)
            (
              at: entry.at,
              level: entry.on.index / (SeverityLevel.values.length - 1),
            ),
        ]),
        description:
            'Chart of ${counted(rated.length, 'entry', 'entries')} for '
            '${count.name} from ${monthAndDay(rated.first.at)} to '
            '${monthAndDay(rated.last.at)}, '
            '${mildest == worst ? 'all $mildest' : '$mildest to $worst'}. The '
            'symptom entries below list each of them.',
      ),
    );
  }
  if (found.isEmpty) return null;
  return (
    plots: _plots(found.take(mostPlots).toList(), period),
    isPartial: found.length > mostPlots,
  );
}

/// The results of [items] whose range of motion can be compared with the newest
/// one of the same exercise.
List<SummaryResult> comparableResults(Iterable<SummaryResult> items) {
  final measured = [
    for (final item in items)
      if (item.ranges.isNotEmpty) item,
  ];
  return [
    for (final item in measured)
      if (item.measuring == measured.last.measuring) item,
  ];
}

/// The range of motion of each session, for the exercises with several sessions
/// that can be compared. A video whose day is unknown has no place in it.
({SummaryPlots plots, bool isPartial})? rangePlots(
  Map<String, List<SummaryResult>> byTitle,
  SummaryPeriod period,
) {
  final found = <SummaryPlot>[];
  for (final MapEntry(key: title, value: items) in byTitle.entries) {
    final sessions = [
      for (final item in comparableResults(items))
        if (item.isDateKnown && item.ranges.length >= _fewestRepetitions)
          (at: item.at, degrees: medianOf(item.ranges)!),
    ];
    if (sessions.length < _fewestMarks) continue;
    final degrees = [for (final session in sessions) session.degrees]..sort();
    final (low, high) = (degrees.first.round(), degrees.last.round());
    // The scale starts at 0, so that a small difference looks small.
    final step = const [
      5,
      10,
      15,
      20,
      30,
      45,
    ].firstWhere((step) => degrees.last <= step * 4, orElse: () => 60);
    final steps = math.max(1, (degrees.last / step).ceil());
    found.add(
      SummaryPlot(
        title: title,
        levels: [for (var i = 0; i <= steps; i++) '${i * step}°'],
        marks: _marks(period, [
          for (final session in sessions)
            (at: session.at, level: session.degrees / (step * steps)),
        ]),
        description:
            'Chart of ${sessions.length} sessions of $title from '
            '${monthAndDay(sessions.first.at)} to '
            '${monthAndDay(sessions.last.at)}. The range of motion was '
            '${low == high ? '$low degrees' : 'between $low and $high degrees'}'
            '. The Motion Coach results below list each session.',
      ),
    );
  }
  if (found.isEmpty) return null;
  return (
    plots: _plots(found.take(mostPlots).toList(), period),
    isPartial: found.length > mostPlots,
  );
}

SummaryPlots _plots(List<SummaryPlot> plots, SummaryPeriod period) {
  final days = period.days;
  // A narrow plot has room for five dates and a wide one for seven.
  final most = days <= 45 ? 5 : 7;
  final step = const [
    1,
    2,
    3,
    5,
    7,
    14,
    28,
  ].firstWhere((step) => days <= step * most, orElse: () => 61);
  return SummaryPlots(
    plots,
    days: days,
    dates: [
      for (var day = 0; day < days; day += step)
        (
          day: day,
          label: _shortDay(
            DateTime(
              period.from.year,
              period.from.month,
              period.from.day + day,
            ),
          ),
        ),
    ],
  );
}

/// The marks of [entries], which are ordered by time.
List<SummaryMark> _marks(
  SummaryPeriod period,
  List<({DateTime at, double level})> entries,
) {
  final counts = <(int, double), int>{};
  final placed = [
    for (final (:at, :level) in entries)
      if (daysFrom(period.from, at) case final day)
        (
          day: day,
          level: level,
          index:
              counts.update(
                (day, level),
                (count) => count + 1,
                ifAbsent: () => 1,
              ) -
              1,
        ),
  ];
  return [
    for (final (:day, :level, :index) in placed)
      (day: day, level: level, index: index, count: counts[(day, level)]!),
  ];
}
