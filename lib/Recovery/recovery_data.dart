import 'package:flutter/material.dart' show Color, DateUtils, IconData;

import '../motion_coach/motion_exercise_catalog.dart' show motionSessionTitle;
import '../services/care_focus.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';

/// What a session practices.
enum PracticeKind {
  movement('Movement', AppIcons.movement),
  speech('Speech', AppIcons.speech),
  motionCoach('Motion Coach', AppIcons.motionCoach);

  const PracticeKind(this.label, this.icon);

  final String label;
  final IconData icon;

  Color colorOf(AppColors colors) =>
      this == PracticeKind.speech ? colors.speech : colors.movement;
}

/// The still picture YouTube serves for a video.
String sessionThumbnailUrl(String videoId) =>
    'https://img.youtube.com/vi/$videoId/hqdefault.jpg';

/// Whole minutes in a catalog length such as "14:05", or null when the
/// catalog has none.
int? sessionMinutes(String length) {
  final parts = length.split(':').map(int.tryParse).toList();
  if (parts.length < 2 || parts.contains(null)) return null;
  final minutes = parts.length == 3 ? parts[0]! * 60 + parts[1]! : parts.first!;
  return minutes < 1 ? 1 : minutes;
}

/// "1 minute" or "35 minutes".
String minutesLabel(int minutes) =>
    '$minutes ${minutes == 1 ? 'minute' : 'minutes'}';

/// "Completed once", "Completed twice", or "Completed 5 times".
String completionLabel(int count) => switch (count) {
  1 => 'Completed once',
  2 => 'Completed twice',
  _ => 'Completed $count times',
};

/// One guided video of the catalog.
class GuidedSession {
  final String videoId;
  final PracticeKind kind;
  final String title;
  final String description;
  final String source;
  final int? minutes;

  const GuidedSession({
    required this.videoId,
    required this.kind,
    required this.title,
    this.description = '',
    this.source = '',
    this.minutes,
  });

  /// Reads a catalog entry: title, description, length, and source.
  factory GuidedSession.fromCatalog(
    String videoId,
    PracticeKind kind,
    List<String>? data,
  ) {
    String field(int index) =>
        data != null && index < data.length ? data[index] : '';
    return GuidedSession(
      videoId: videoId,
      kind: kind,
      title: field(0).isEmpty ? 'Guided session' : field(0),
      description: field(1),
      minutes: sessionMinutes(field(2)),
      // The catalog stores the credit with its prefix.
      source: field(3).replaceFirst('Source: ', ''),
    );
  }

  String? get lengthLabel => minutes == null ? null : '$minutes min';

  static final RegExp _chairWords = RegExp(
    r'\b(chair|seated)\b',
    caseSensitive: false,
  );

  /// Whether the catalog describes the session as seated or done with a chair.
  /// False means that the catalog does not say, so it never reads as standing.
  bool get usesChair => _chairWords.hasMatch('$title $description');

  /// The kind and the length for a screen reader, which reads "min" as a word.
  String get spokenSummary => [
    kind.label,
    if (minutes case final minutes?) minutesLabel(minutes),
  ].join(', ');

  String get playerRoute =>
      kind == PracticeKind.speech ? '/speechAudio' : '/exerciseVideoScreen';
}

/// Saves a completed [session]. Returns null when it was not saved.
Future<SavedPractice?> recordGuidedSession(
  Singleton singleton,
  GuidedSession session,
  DateTime completedAt,
) => session.kind == PracticeKind.speech
    ? singleton.recordSpeechExerciseSession(
        session.videoId,
        completedAt: completedAt,
      )
    : singleton.recordPhysicalExerciseSession(
        session.videoId,
        completedAt: completedAt,
      );

/// How often [session] is in the history on [day].
int timesRecordedOn(Singleton singleton, String videoId, DateTime day) =>
    singleton.recoverySessions.where((session) {
      final at = DateTime.tryParse(
        session['completed_at']?.toString() ?? '',
      )?.toLocal();
      return session['video_id'] == videoId && DateUtils.isSameDay(at, day);
    }).length;

/// Sessions done this week beside the goal for each kind.
class WeekProgress {
  final int movementDone;
  final int movementGoal;
  final int speechDone;
  final int speechGoal;

  const WeekProgress({
    required this.movementDone,
    required this.movementGoal,
    required this.speechDone,
    required this.speechGoal,
  });

  /// Movement and speech in the order shown, with the sessions done and the
  /// goal of each.
  List<(PracticeKind, int, int)> get byKind => [
    (PracticeKind.movement, movementDone, movementGoal),
    (PracticeKind.speech, speechDone, speechGoal),
  ];

  int get done => movementDone + speechDone;
  int get goal => movementGoal + speechGoal;
  int get movementLeft => _left(movementDone, movementGoal);
  int get speechLeft => _left(speechDone, speechGoal);

  static int _left(int done, int goal) => done >= goal ? 0 : goal - done;
}

/// One completed session, ready to show.
class HistoryEntry {
  final String id;
  final PracticeKind kind;
  final String title;
  final DateTime? completedAt;

  const HistoryEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.completedAt,
  });
}

/// The completed sessions of one calendar month, newest first.
class HistoryMonth {
  /// The first day of the month, or null for sessions with no date.
  final DateTime? month;
  final List<HistoryEntry> entries;

  const HistoryMonth(this.month, this.entries);
}

/// Identifies the inputs of a [RecoverySnapshot]. Equal versions give equal
/// snapshots, so a notification that leaves the version alone needs no work.
typedef RecoveryVersion = (int, int, int, int, DateTime, Set<CareFocus>);

/// Why the plan starts with a session, in terms of the two things that chose
/// it: how often it has been completed, and the goal it counts toward.
String suggestionReason({
  required PracticeKind kind,
  required int timesCompleted,
  required int sessionsLeft,
}) {
  final reason = timesCompleted == 0
      ? "It isn't in your history yet"
      : "It's one of the ${kind.label.toLowerCase()} sessions you've completed "
            'least often';
  return sessionsLeft == 0
      ? '$reason.'
      : '$reason, and it counts toward your weekly '
            '${kind.label.toLowerCase()} goal.';
}

/// Everything the Practice tab shows, derived once for each change.
class RecoverySnapshot {
  /// Most sessions the plan lists at once.
  static const int planLength = 4;

  final RecoveryVersion version;
  final WeekProgress week;

  /// The next session first. Empty only without a catalog.
  final List<GuidedSession> plan;

  /// Why the first session of [plan] is suggested.
  final String planReason;
  final List<HistoryMonth> months;
  final int total;

  /// Sessions for each local day that has one.
  final Map<DateTime, int> sessionsByDay;
  final DateTime today;

  const RecoverySnapshot._({
    required this.version,
    required this.week,
    required this.plan,
    required this.planReason,
    required this.months,
    required this.total,
    required this.sessionsByDay,
    required this.today,
  });

  static RecoveryVersion versionOf(Singleton singleton) => (
    singleton.healthDataVersion,
    singleton.recoverySessions.length,
    singleton.weeklySpeechExerciseGoal,
    singleton.weeklyPhysicalExerciseGoal,
    DateUtils.dateOnly(DateTime.now()),
    CareFocusStore.shared.selected,
  );

  factory RecoverySnapshot.read(Singleton singleton) {
    final version = versionOf(singleton);
    final today = version.$5;
    final entries = [
      for (final session in singleton.recoverySessions) _entryOf(session),
    ]..sort(_newestFirst);

    final monday = DateTime(
      today.year,
      today.month,
      today.day - (today.weekday - DateTime.monday),
    );
    final sessionsByDay = <DateTime, int>{};
    final months = <HistoryMonth>[];
    var movementDone = 0;
    var speechDone = 0;
    for (final entry in entries) {
      final date = entry.completedAt;
      final month = date == null ? null : DateTime(date.year, date.month);
      if (months.isEmpty || months.last.month != month) {
        months.add(HistoryMonth(month, []));
      }
      months.last.entries.add(entry);
      if (date == null) continue;
      sessionsByDay.update(
        DateUtils.dateOnly(date),
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      if (date.isBefore(monday)) continue;
      if (entry.kind == PracticeKind.speech) {
        speechDone += 1;
      } else {
        movementDone += 1;
      }
    }

    final week = WeekProgress(
      movementDone: movementDone,
      movementGoal: singleton.weeklyPhysicalExerciseGoal,
      speechDone: speechDone,
      speechGoal: singleton.weeklySpeechExerciseGoal,
    );
    final plan = _planFor(singleton, week, version.$6);
    return RecoverySnapshot._(
      version: version,
      week: week,
      plan: plan,
      planReason: switch (plan.firstOrNull) {
        null => '',
        final session => suggestionReason(
          kind: session.kind,
          timesCompleted: session.kind == PracticeKind.speech
              ? singleton.speechSessionCountForVideo(session.videoId)
              : singleton.exerciseSessionCountForVideo(session.videoId),
          sessionsLeft: session.kind == PracticeKind.speech
              ? week.speechLeft
              : week.movementLeft,
        ),
      },
      months: months,
      total: entries.length,
      sessionsByDay: sessionsByDay,
      today: today,
    );
  }

  static List<GuidedSession> _planFor(
    Singleton singleton,
    WeekProgress week,
    Set<CareFocus> focus,
  ) {
    final kinds = planKinds(
      movementLeft: week.movementLeft,
      speechLeft: week.speechLeft,
      speechFirst:
          focus.contains(CareFocus.speech) &&
          !focus.contains(CareFocus.movement),
      limit: planLength,
    );
    final movement = singleton
        .recommendedPhysicalExerciseIds(limit: planLength)
        .iterator;
    final speech = singleton
        .recommendedSpeechExerciseIds(limit: planLength)
        .iterator;
    final plan = <GuidedSession>[];
    for (final kind in kinds) {
      final isSpeech = kind == PracticeKind.speech;
      final ids = isSpeech ? speech : movement;
      if (!ids.moveNext()) continue;
      final catalog = isSpeech ? singleton.speeches : singleton.exercises;
      plan.add(
        GuidedSession.fromCatalog(ids.current, kind, catalog[ids.current]),
      );
    }
    return plan;
  }

  static HistoryEntry _entryOf(Map<String, dynamic> session) {
    final isMotion =
        session['video_id']?.toString().startsWith(
          Singleton.motionSessionIdPrefix,
        ) ??
        false;
    final kind = isMotion
        ? PracticeKind.motionCoach
        : session['type'] == Singleton.recoveryTypeSpeech
        ? PracticeKind.speech
        : PracticeKind.movement;
    final title = session['title']?.toString().trim() ?? '';
    return HistoryEntry(
      id: session['id']?.toString() ?? '',
      kind: kind,
      title: title.isEmpty
          ? '${kind.label} session'
          : isMotion
          ? motionSessionTitle(title)
          : title,
      completedAt: DateTime.tryParse(
        session['completed_at']?.toString() ?? '',
      )?.toLocal(),
    );
  }

  /// Sessions with no date go last.
  static int _newestFirst(HistoryEntry a, HistoryEntry b) {
    final first = a.completedAt;
    final second = b.completedAt;
    if (first == null || second == null) {
      return first == second ? 0 : (first == null ? 1 : -1);
    }
    return second.compareTo(first);
  }
}

/// The order of the coming sessions: always the kind with the most left to
/// do, so the two goals finish together. A tie goes to movement, or to
/// speech when [speechFirst] is true.
///
/// With both goals met, or none set, one session of each kind is offered so
/// that a person can still practice.
List<PracticeKind> planKinds({
  required int movementLeft,
  required int speechLeft,
  required bool speechFirst,
  required int limit,
}) {
  var movement = movementLeft;
  var speech = speechLeft;
  if (movement + speech == 0) movement = speech = 1;
  final kinds = <PracticeKind>[];
  while (kinds.length < limit && movement + speech > 0) {
    if (speech > movement || (speech == movement && speechFirst)) {
      kinds.add(PracticeKind.speech);
      speech -= 1;
    } else {
      kinds.add(PracticeKind.movement);
      movement -= 1;
    }
  }
  return kinds;
}

const List<String> monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const List<String> weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// A day as "Today", "Yesterday", "December 20", or "December 20, 2025" for
/// another year.
String formatRecoveryDate(DateTime date, [DateTime? now]) {
  final today = now ?? DateTime.now();
  return _nearDayName(date, today) ??
      '${monthNames[date.month - 1]} ${date.day}'
          '${date.year == today.year ? '' : ', ${date.year}'}';
}

/// The day and time of a history row, such as "Today, 7:29 PM" or
/// "Sat, Dec 26, 6:45 PM".
String formatHistoryTime(DateTime? date, [DateTime? now]) {
  if (date == null) return 'Date unavailable';
  final today = now ?? DateTime.now();
  final day =
      _nearDayName(date, today) ??
      '${weekdayNames[date.weekday - 1].substring(0, 3)}, '
          '${monthNames[date.month - 1].substring(0, 3)} ${date.day}'
          '${date.year == today.year ? '' : ', ${date.year}'}';
  if (!_hasTime(date)) return day;
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  return '$day, $hour:$minute ${date.hour >= 12 ? 'PM' : 'AM'}';
}

/// The value to save for a session done on [day], as a date without a time.
///
/// Nobody asked for the hour, and a history row must not show one. Noon keeps
/// the day the same in nearby time zones.
DateTime completionOn(DateTime day) =>
    DateTime(day.year, day.month, day.day, 12);

/// Whether a saved completion has a time of day. A value from [completionOn]
/// falls on an exact quarter of an hour in every time zone, and a real moment
/// has seconds.
bool _hasTime(DateTime date) =>
    date.minute % 15 != 0 ||
    date.second != 0 ||
    date.millisecond != 0 ||
    date.microsecond != 0;

String? _nearDayName(DateTime date, DateTime today) {
  if (DateUtils.isSameDay(date, today)) return 'Today';
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  return DateUtils.isSameDay(date, yesterday) ? 'Yesterday' : null;
}
