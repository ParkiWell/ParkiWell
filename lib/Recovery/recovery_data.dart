import 'package:flutter/material.dart' show Color, DateUtils, IconData;

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_exercise_catalog.dart'
    show manualExerciseFor, motionSessionTitle;
import '../services/care_focus.dart';
import '../services/home_layout.dart';
import '../services/practice_suggestion.dart';
import '../services/practice_week.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';

export '../services/practice_suggestion.dart' show sessionMinutes;

/// What a session practices. Each one has its own videos and its own goal.
enum PracticeKind {
  movement('Movement', AppIcons.movement),
  speech('Speech', AppIcons.speech);

  const PracticeKind(this.label, this.icon);

  final String label;
  final IconData icon;

  Color colorOf(AppColors colors) =>
      this == PracticeKind.speech ? colors.speech : colors.movement;
}

/// The kinds of practice that the history can show on their own.
enum HistoryGroup {
  motionCoach('Motion Coach'),
  withoutCamera('Exercises without the camera'),
  movementVideos('Movement videos'),
  speechVideos('Speech videos'),
  otherMovement('Other movement');

  const HistoryGroup(this.label);

  final String label;
}

/// What one row of the history is.
enum HistoryKind {
  exercise(
    'Motion Coach exercise',
    HistoryGroup.motionCoach,
    AppIcons.motionCoach,
  ),
  routine('Motion Coach routine', HistoryGroup.motionCoach, AppIcons.routine),
  manualExercise(
    'Exercise without the camera',
    HistoryGroup.withoutCamera,
    AppIcons.movement,
  ),
  movementVideo(
    'Movement video',
    HistoryGroup.movementVideos,
    AppIcons.practice,
  ),
  speechVideo('Speech video', HistoryGroup.speechVideos, AppIcons.speech),
  speechTalk('Talk about speech', HistoryGroup.speechVideos, AppIcons.book),
  otherMovement('Other movement', HistoryGroup.otherMovement, AppIcons.walk);

  const HistoryKind(this.label, this.group, this.icon);

  /// Reads the kind of a stored practice record.
  factory HistoryKind.of(Map<String, dynamic> session) {
    final videoId = session['video_id']?.toString() ?? '';
    if (isOtherMovement(session)) return otherMovement;
    if (videoId.startsWith(motionSessionIdPrefix)) {
      if (manualExerciseFor(videoId) != null) return manualExercise;
      return motionExerciseOf(session) == null ? routine : exercise;
    }
    if (session['type'] != Singleton.recoveryTypeSpeech) return movementVideo;
    return speechTalks.contains(videoId) ? speechTalk : speechVideo;
  }

  final String label;
  final HistoryGroup group;
  final IconData icon;

  Color colorOf(AppColors colors) =>
      group == HistoryGroup.speechVideos ? colors.speech : colors.movement;

  /// Whether Motion Coach may have a result of it.
  bool get isMeasured => group == HistoryGroup.motionCoach;
}

/// Says why several exercises raise a count by one.
const String exerciseCountRule =
    'Motion Coach exercises done on the same day count as one movement '
    'session.';

/// The still picture YouTube serves for a video.
String sessionThumbnailUrl(String videoId) =>
    'https://img.youtube.com/vi/$videoId/hqdefault.jpg';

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

  /// The video that the app suggests.
  factory GuidedSession.suggested(
    Singleton singleton,
    VideoSuggestion suggestion,
  ) => GuidedSession._of(
    singleton,
    suggestion.isSpeech ? PracticeKind.speech : PracticeKind.movement,
    suggestion.videoId,
  );

  factory GuidedSession._of(
    Singleton singleton,
    PracticeKind kind,
    String videoId,
  ) => GuidedSession.fromCatalog(
    videoId,
    kind,
    (kind == PracticeKind.speech
        ? singleton.speeches
        : singleton.exercises)[videoId],
  );

  String? get lengthLabel => minutes == null ? null : '$minutes min';

  /// Whether it is a talk to learn from. A talk has no exercises to complete.
  bool get isTalk => speechTalks.contains(videoId);

  /// See [describesChair].
  bool get usesChair => describesChair(title, description);

  /// The kind and the length for a screen reader, which reads "min" as a word.
  String get spokenSummary => [
    kind.label,
    if (minutes case final minutes?) minutesLabel(minutes),
  ].join(', ');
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

extension PracticeWeekKinds on PracticeWeek {
  /// Movement and speech in the standard order, with the sessions done and the
  /// goal of each.
  List<(PracticeKind, int, int)> get byKind => [
    (PracticeKind.movement, movementDone, movementGoal),
    (PracticeKind.speech, speechDone, speechGoal),
  ];
}

/// The practice of the week of [now], for every screen that shows it.
PracticeWeek practiceWeekOf(Singleton singleton, DateTime now) =>
    PracticeWeek.of(
      singleton.recoverySessions,
      movementGoal: singleton.weeklyPhysicalExerciseGoal,
      speechGoal: singleton.weeklySpeechExerciseGoal,
      now: now,
    );

/// The practice to lead with, for every screen that suggests one. See
/// [suggestPractice].
PracticeSuggestion? practiceSuggestionOf(Singleton singleton) =>
    suggestPractice(
      sessions: singleton.recoverySessions,
      priorities: CareFocusStore.shared.priorities,
      isCoachAvailable: motionCoachAvailable,
      movementVideos: singleton.suggestedExerciseVideos,
      speechVideos: singleton.suggestedSpeechVideos,
    );

/// One completed session, ready to show.
class HistoryEntry {
  final String id;
  final HistoryKind kind;
  final String title;
  final DateTime? completedAt;

  const HistoryEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.completedAt,
  });

  /// Reads a stored practice record.
  factory HistoryEntry.of(Map<String, dynamic> session) {
    final kind = HistoryKind.of(session);
    final title = session['title']?.toString().trim() ?? '';
    return HistoryEntry(
      id: session['id']?.toString() ?? '',
      kind: kind,
      title: title.isEmpty
          ? kind.label
          : kind.isMeasured || kind == HistoryKind.manualExercise
          ? motionSessionTitle(title)
          : title,
      completedAt: DateTime.tryParse(
        session['completed_at']?.toString() ?? '',
      )?.toLocal(),
    );
  }
}

/// The completed sessions of one day, newest first.
class HistoryDay {
  /// Midnight at the start of the day, or null for sessions with no date.
  final DateTime? day;
  final List<HistoryEntry> entries;

  const HistoryDay(this.day, this.entries);

  /// Groups [entries], which are in order, by day.
  static List<HistoryDay> group(Iterable<HistoryEntry> entries) {
    final days = <HistoryDay>[];
    for (final entry in entries) {
      final at = entry.completedAt;
      final day = at == null ? null : DateUtils.dateOnly(at);
      if (days.isEmpty || days.last.day != day) days.add(HistoryDay(day, []));
      days.last.entries.add(entry);
    }
    return days;
  }
}

/// Identifies the inputs of a [RecoverySnapshot]. Equal versions give equal
/// snapshots, so a notification that leaves the version alone needs no work.
typedef RecoveryVersion = (int, int, int, int, DateTime, Priorities, bool);

/// Everything the Practice tab shows, derived once for each change.
class RecoverySnapshot {
  /// Weeks in the calendar of the history.
  static const int calendarWeeks = 4;

  final RecoveryVersion version;

  /// The last weeks, oldest first. The last one is this week.
  final List<PracticeWeek> weeks;

  /// The video to lead with, or null while a Motion Coach exercise leads.
  final GuidedSession? leadVideo;

  final CoachPractice coach;

  /// Why it is worth doing the suggested practice now, or null when the records
  /// give no reason.
  final String? reason;

  /// Movement and speech in the order in which the page shows them.
  final List<PracticeKind> kinds;

  /// One more video of each kind, in the order of [kinds].
  final List<GuidedSession> videos;

  /// Every completed session, newest first.
  final List<HistoryEntry> entries;
  final DateTime today;

  const RecoverySnapshot._({
    required this.version,
    required this.weeks,
    required this.leadVideo,
    required this.coach,
    required this.reason,
    required this.kinds,
    required this.videos,
    required this.entries,
    required this.today,
  });

  PracticeWeek get week => weeks.last;

  static RecoveryVersion versionOf(Singleton singleton) => (
    singleton.healthDataVersion,
    singleton.recoverySessions.length,
    singleton.weeklySpeechExerciseGoal,
    singleton.weeklyPhysicalExerciseGoal,
    DateUtils.dateOnly(DateTime.now()),
    CareFocusStore.shared.priorities,
    motionCoachAvailable,
  );

  factory RecoverySnapshot.read(Singleton singleton) {
    final version = versionOf(singleton);
    final today = version.$5;
    final sessions = singleton.recoverySessions;
    final entries = [for (final session in sessions) HistoryEntry.of(session)]
      ..sort(_newestFirst);

    final weeks = [
      for (var ago = calendarWeeks - 1; ago >= 0; ago--)
        practiceWeekOf(
          singleton,
          DateTime(today.year, today.month, today.day - 7 * ago),
        ),
    ];

    final suggestion = practiceSuggestionOf(singleton);
    final lead = suggestion is VideoSuggestion
        ? GuidedSession.suggested(singleton, suggestion)
        : null;
    final kinds = [
      for (final area in HomeLayout.of(version.$6).practiceKinds)
        area == CareFocus.speech ? PracticeKind.speech : PracticeKind.movement,
    ];
    return RecoverySnapshot._(
      version: version,
      weeks: weeks,
      leadVideo: lead,
      coach: coachPracticeOf(sessions, today),
      reason: _reasonFor(lead?.kind, weeks.last, entries, today),
      kinds: kinds,
      videos: [
        for (final kind in kinds)
          for (final id
              in (kind == PracticeKind.speech
                      ? singleton.recommendedSpeechExerciseIds(limit: 2)
                      : singleton.recommendedPhysicalExerciseIds())
                  .where((id) => id != lead?.videoId)
                  .take(1))
            GuidedSession._of(singleton, kind, id),
      ],
      entries: entries,
      today: today,
    );
  }

  /// The weekly goal is the one reason that the records support. Another
  /// exercise on the same day does not bring it closer. A null [video] stands
  /// for a Motion Coach exercise.
  static String? _reasonFor(
    PracticeKind? video,
    PracticeWeek week,
    List<HistoryEntry> entries,
    DateTime today,
  ) {
    if (video == PracticeKind.speech) {
      return week.speechLeft > 0
          ? 'Counts toward your weekly speech goal.'
          : null;
    }
    final countedToday =
        video == null &&
        entries.any(
          (entry) =>
              (entry.kind == HistoryKind.exercise ||
                  entry.kind == HistoryKind.manualExercise) &&
              DateUtils.isSameDay(entry.completedAt, today),
        );
    return week.movementLeft > 0 && !countedToday
        ? 'Counts toward your weekly movement goal.'
        : null;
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

/// The time of a history row, such as "7:29 PM", or null for a session that was
/// logged for a day only.
String? historyTime(DateTime? date, {required bool is24Hour}) =>
    date != null && _hasTime(date) ? clockText(date, is24Hour: is24Hour) : null;

/// The value to save for a session done on [day], as a date without a time.
///
/// Nobody asked for the hour, and a history row must not show one. Noon keeps
/// the day the same in nearby time zones.
DateTime completionOn(DateTime day) =>
    DateTime(day.year, day.month, day.day, 12);

/// The value to save for a session done at a time that the person chose. The
/// second tells it apart from a value of [completionOn].
DateTime completionAt(DateTime time) =>
    DateTime(time.year, time.month, time.day, time.hour, time.minute, 1);

/// Whether a saved completion has a time of day. A value from [completionOn]
/// falls on an exact quarter of an hour in every time zone, and a real moment
/// has seconds.
bool _hasTime(DateTime date) =>
    date.minute % 15 != 0 ||
    date.second != 0 ||
    date.millisecond != 0 ||
    date.microsecond != 0;
