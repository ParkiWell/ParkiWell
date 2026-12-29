import 'package:flutter/material.dart' show Color, DateUtils, IconData;

import '../services/care_focus.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';

/// What a session practices.
enum PracticeKind {
  movement('Movement', AppIcons.movement),
  speech('Speech', AppIcons.speech),
  motionCoach('Motion coach', AppIcons.motionCoach);

  const PracticeKind(this.label, this.icon);

  final String label;
  final IconData icon;

  Color colorOf(AppColors colors) =>
      this == PracticeKind.speech ? colors.speech : colors.movement;

  /// The lighter partner of [colorOf], for a sheen and never for text.
  Color sheenOf(AppColors colors) =>
      this == PracticeKind.speech ? colors.primaryLight : colors.secondaryLight;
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
      source: field(3),
    );
  }

  String? get lengthLabel => minutes == null ? null : '$minutes min';

  /// The kind and the length as one phrase.
  String get summary =>
      minutes == null ? kind.label : '${kind.label}, $minutes min';

  /// [summary] for a screen reader, which reads "min" as a word.
  String get spokenSummary => minutes == null
      ? kind.label
      : '${kind.label}, $minutes ${minutes == 1 ? 'minute' : 'minutes'}';

  String get playerRoute =>
      kind == PracticeKind.speech ? '/speechAudio' : '/exerciseVideoScreen';
}

/// Saves a completed [session] and returns how often it has been done.
Future<int> recordGuidedSession(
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

  int get done => movementDone + speechDone;
  int get goal => movementGoal + speechGoal;
  int get movementLeft => _left(movementDone, movementGoal);
  int get speechLeft => _left(speechDone, speechGoal);
  int get left => movementLeft + speechLeft;

  /// True when each kind reached its own goal. Extra sessions of one kind
  /// do not stand in for the other.
  bool get isComplete => goal > 0 && left == 0;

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

/// Everything the Recovery tab shows, derived once for each change.
class RecoverySnapshot {
  /// Most sessions the plan lists at once.
  static const int planLength = 4;

  final RecoveryVersion version;
  final WeekProgress week;

  /// The next session first. Empty only without a catalog.
  final List<GuidedSession> plan;
  final List<HistoryMonth> months;
  final int total;

  /// Sessions for each local day that has one.
  final Map<DateTime, int> sessionsByDay;
  final DateTime today;

  const RecoverySnapshot._({
    required this.version,
    required this.week,
    required this.plan,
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
    return RecoverySnapshot._(
      version: version,
      week: week,
      plan: _planFor(singleton, week, version.$6),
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
    const motionTitlePrefix = 'Motion coach: ';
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
          : isMotion && title.startsWith(motionTitlePrefix)
          ? title.substring(motionTitlePrefix.length)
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

String? _nearDayName(DateTime date) {
  final now = DateTime.now();
  if (DateUtils.isSameDay(date, now)) return 'Today';
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  return DateUtils.isSameDay(date, yesterday) ? 'Yesterday' : null;
}

/// A day as "Today", "Yesterday", or its full date.
String formatRecoveryDate(DateTime date) =>
    _nearDayName(date) ??
    '${monthNames[date.month - 1]} ${date.day}, ${date.year}';

/// The day and time of a history row. The month and year are in the heading
/// above the row.
String formatHistoryTime(DateTime? date) {
  if (date == null) return 'Date unavailable';
  final day =
      _nearDayName(date) ?? '${weekdayNames[date.weekday - 1]} ${date.day}';
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  return '$day, $hour:$minute ${date.hour >= 12 ? 'PM' : 'AM'}';
}
