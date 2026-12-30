/// The one practice that the app suggests. Home, Practice, and Motion Coach
/// all show this answer.
///
/// It uses the saved priorities and the dates of the practice records. It does
/// not judge results, and it never suggests a standing exercise, because the
/// app cannot know whether someone is steady on their feet.
library;

import 'package:flutter/material.dart' show DateUtils;

import '../motion_coach/motion_exercise_catalog.dart';
import 'care_focus.dart';
import 'dose_changes.dart' show readMoment;
import 'home_layout.dart';
import 'practice_week.dart';

sealed class PracticeSuggestion {
  const PracticeSuggestion({this.lastDone});

  /// When it was last done, or null when it is not in the history.
  final DateTime? lastDone;
}

/// An exercise with Motion Coach.
class ExerciseSuggestion extends PracticeSuggestion {
  const ExerciseSuggestion(this.exercise, {super.lastDone});

  final MotionExerciseDefinition exercise;
}

/// A guided video of the catalog.
class VideoSuggestion extends PracticeSuggestion {
  const VideoSuggestion(this.videoId, {required this.isSpeech, super.lastDone});

  final String videoId;
  final bool isSpeech;
}

/// Every seated exercise that Motion Coach can measure. Neighbors use different
/// parts of the body, so one exercise after the other gives each part a rest.
const List<MotionExerciseDefinition> suggestedExercises =
    <MotionExerciseDefinition>[
      seatedArmRaiseExercise,
      seatedAlternatingMarchExercise,
      seatedTrunkLeanExercise,
      seatedElbowFlexionExercise,
      seatedKneeExtensionExercise,
      seatedUpperBodyTurnExercise,
      seatedForwardReachExercise,
      seatedHeelRaiseExercise,
      seatedChestPressExercise,
      seatedToeLiftExercise,
    ];

/// The exercise that is not in the practice records yet, or else the one done
/// longest ago.
ExerciseSuggestion suggestExercise(Iterable<Map<String, dynamic>> sessions) {
  final last = _lastDone(sessions, motionExerciseOf);
  final next = suggestedExercises.reduce((a, b) {
    final first = last[a.exerciseId];
    final second = last[b.exerciseId];
    if (first == null) return a;
    return second == null || second.isBefore(first) ? b : a;
  });
  return ExerciseSuggestion(next, lastDone: last[next.exerciseId]);
}

/// What the practice records say about Motion Coach: the exercise to offer next,
/// or null before the first one, and the short name of the last exercise or
/// routine of today.
typedef CoachPractice = ({MotionExerciseDefinition? next, String? doneToday});

/// Reads every record, so a page asks once for each change of the records.
CoachPractice coachPracticeOf(
  Iterable<Map<String, dynamic>> sessions,
  DateTime now,
) {
  final coached = sessions.where(isMotionCoachSession);
  DateTime? latest;
  String? doneToday;
  for (final session in coached) {
    final at = readMoment(session['completed_at'])?.toLocal();
    if (at == null || !DateUtils.isSameDay(at, now)) continue;
    if (latest != null && at.isBefore(latest)) continue;
    latest = at;
    doneToday = motionSessionTitle('${session['title'] ?? ''}');
  }
  return (
    next: coached.isEmpty ? null : suggestExercise(sessions).exercise,
    doneToday: doneToday,
  );
}

/// The practice to lead with.
///
/// [movementVideos] and [speechVideos] are the catalog entries that may be
/// suggested, by video id. A video stands in for the exercise while Motion
/// Coach is not available. Null only without any entry.
PracticeSuggestion? suggestPractice({
  required Iterable<Map<String, dynamic>> sessions,
  required Priorities priorities,
  required bool isCoachAvailable,
  required Map<String, List<String>> movementVideos,
  required Map<String, List<String>> speechVideos,
}) {
  final isSpeech = HomeLayout.of(priorities).leadsWithSpeech;
  if (!isSpeech && isCoachAvailable) return suggestExercise(sessions);
  final videoId = videosByUse(
    isSpeech ? speechVideos : movementVideos,
    sessions,
  ).firstOrNull;
  if (videoId == null) return null;
  return VideoSuggestion(
    videoId,
    isSpeech: isSpeech,
    lastDone: _lastDone(sessions, _videoOf)[videoId],
  );
}

/// The ids of [catalog] with the least completed video first. Among equals the
/// shorter one comes first, and then the title decides.
List<String> videosByUse(
  Map<String, List<String>> catalog,
  Iterable<Map<String, dynamic>> sessions,
) {
  final times = <String, int>{};
  for (final session in sessions) {
    final id = _videoOf(session);
    if (id != null) times.update(id, (count) => count + 1, ifAbsent: () => 1);
  }
  // A video without a length comes after the ones that have one.
  int minutes(String id) => sessionMinutes(catalog[id]![2]) ?? 1 << 20;
  return catalog.keys.toList()..sort((a, b) {
    final byUse = (times[a] ?? 0).compareTo(times[b] ?? 0);
    if (byUse != 0) return byUse;
    final byLength = minutes(a).compareTo(minutes(b));
    return byLength != 0
        ? byLength
        : catalog[a]!.first.compareTo(catalog[b]!.first);
  });
}

/// Whole minutes in a catalog length such as "14:05", or null when the
/// catalog has none.
int? sessionMinutes(String length) {
  final parts = length.split(':').map(int.tryParse).toList();
  if (parts.length < 2 || parts.contains(null)) return null;
  final minutes = parts.length == 3 ? parts[0]! * 60 + parts[1]! : parts.first!;
  return minutes < 1 ? 1 : minutes;
}

final RegExp _chairWords = RegExp(r'\b(chair|seated)\b', caseSensitive: false);

/// Whether the words of a catalog entry describe a session as seated or done
/// with a chair. False means that they do not say, so it never reads as
/// standing.
bool describesChair(String title, String description) =>
    _chairWords.hasMatch('$title $description');

String? _videoOf(Map<String, dynamic> session) =>
    session['video_id']?.toString();

Map<String, DateTime> _lastDone(
  Iterable<Map<String, dynamic>> sessions,
  String? Function(Map<String, dynamic> session) keyOf,
) {
  final last = <String, DateTime>{};
  for (final session in sessions) {
    final key = keyOf(session);
    final at = readMoment(session['completed_at'])?.toLocal();
    if (key == null || at == null) continue;
    if (last[key]?.isBefore(at) ?? true) last[key] = at;
  }
  return last;
}
