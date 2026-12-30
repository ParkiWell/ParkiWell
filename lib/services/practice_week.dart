/// What counts as practice this week, against the weekly goals.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../motion_coach/motion_exercise_catalog.dart';
import 'dose_changes.dart' show readMoment;

/// Marks a Motion Coach session in the practice records. Its ids are not video
/// ids, so they have a prefix of their own.
const String motionSessionIdPrefix = 'motion:';

/// The `video_id` of a practice record for the Motion Coach routine
/// [routineId].
///
/// The account stores at most 32 characters. A routine whose id fits stays
/// readable, and a longer one becomes a digest, which is the same each time and
/// different for each routine.
String motionVideoId(String routineId) {
  final id = '$motionSessionIdPrefix$routineId';
  if (id.length <= 32) return id;
  final digest = sha256.convert(utf8.encode(routineId)).toString();
  return '${motionSessionIdPrefix}h:${digest.substring(0, 22)}';
}

const String _otherMovementStart = 'other:';

/// The routine id of a movement that the person names, such as a walk or a
/// class.
///
/// It is stored like a Motion Coach session. Earlier versions of the app and
/// their backup files know no other id beside the ones of videos and would drop
/// the record.
String otherMovementId(String name) {
  final digest = sha256.convert(utf8.encode(name.trim().toLowerCase()));
  return '$_otherMovementStart${'$digest'.substring(0, 19)}';
}

/// Whether a practice record is a movement that the person named.
bool isOtherMovement(Map<String, dynamic> session) => '${session['video_id']}'
    .startsWith('$motionSessionIdPrefix$_otherMovementStart');

/// Whether [session] is an exercise or a routine of Motion Coach, with or
/// without the camera.
bool isMotionCoachSession(Map<String, dynamic> session) =>
    '${session['video_id']}'.startsWith(motionSessionIdPrefix) &&
    !isOtherMovement(session);

/// Speech videos that are talks or introductions, by video id. They are there to
/// learn from. The app does not suggest them, and they count toward no goal.
const Set<String> speechTalks = {
  '0ndTdBnVwFY',
  'fJXCDDZJLDg',
  'zO5KQb4mUFA',
  'kGZYg19rYCU',
  'BNZ3XrGc-aw',
  'WjQRwn8SFZk',
};

/// How the routine id of a single exercise starts. Earlier versions wrote the
/// second form.
const List<String> _singleExerciseIds = ['check:', 'single_'];

final Map<String, String> _exerciseByVideoId = {
  for (final exercise in motionExerciseCatalog)
    for (final start in _singleExerciseIds)
      motionVideoId('$start${exercise.exerciseId}'): exercise.exerciseId,
  // Done without the camera and marked as complete.
  for (final exercise in motionExerciseCatalog)
    motionVideoId(manualExerciseId(exercise)): exercise.exerciseId,
};

final Map<String, String> _exerciseByTitle = {
  for (final exercise in motionExerciseCatalog)
    for (final title in {exercise.title, exercise.shortTitle})
      title: exercise.exerciseId,
};

/// The Motion Coach exercise that a practice record is about, or null for a
/// routine, a video, and a movement that the person named.
String? motionExerciseOf(Map<String, dynamic> session) {
  final videoId = session['video_id']?.toString() ?? '';
  if (!videoId.startsWith(motionSessionIdPrefix) || isOtherMovement(session)) {
    return null;
  }
  return _exerciseByVideoId[videoId] ??
      _exerciseByTitle['${session['title'] ?? ''}'.replaceFirst(
        motionTitlePrefix,
        '',
      )];
}

/// The practice of one week, Monday to Sunday.
///
/// Single Motion Coach exercises take a few minutes each. Those of one day
/// count together as one movement session. A routine, a video, and a movement
/// that the person named count as one each. The history still lists every one of
/// them.
class PracticeWeek {
  const PracticeWeek({
    this.movement = const [],
    this.speech = const [],
    this.movementGoal = 0,
    this.speechGoal = 0,
    this.combinesExercises = false,
  });

  /// Counts [sessions], which are the stored practice records, for the week of
  /// [now].
  factory PracticeWeek.of(
    Iterable<Map<String, dynamic>> sessions, {
    required int movementGoal,
    required int speechGoal,
    required DateTime now,
  }) {
    final start = startOf(now);
    final end = DateTime(start.year, start.month, start.day + 7);
    final movement = <DateTime>[];
    final speech = <DateTime>[];
    final exerciseDays = <DateTime, DateTime>{};
    var exercises = 0;
    for (final session in sessions) {
      final at = readMoment(session['completed_at'])?.toLocal();
      if (at == null || at.isBefore(start) || !at.isBefore(end)) continue;
      if (session['type'] == 'speech') {
        if (!speechTalks.contains(session['video_id'])) speech.add(at);
      } else if (motionExerciseOf(session) == null) {
        movement.add(at);
      } else {
        // The first exercise of the day stands for all of them.
        exercises += 1;
        final day = DateTime(at.year, at.month, at.day);
        final first = exerciseDays[day];
        if (first == null || at.isBefore(first)) exerciseDays[day] = at;
      }
    }
    return PracticeWeek(
      movement: [...movement, ...exerciseDays.values]..sort(),
      speech: speech..sort(),
      movementGoal: movementGoal,
      speechGoal: speechGoal,
      combinesExercises: exercises > exerciseDays.length,
    );
  }

  /// Midnight at the start of the Monday of the week of [now].
  static DateTime startOf(DateTime now) =>
      DateTime(now.year, now.month, now.day - (now.weekday - DateTime.monday));

  /// When each session that counts was finished, oldest first.
  final List<DateTime> movement;
  final List<DateTime> speech;

  /// Sessions planned for each week, or 0 without a goal.
  final int movementGoal;
  final int speechGoal;

  /// Whether a day of this week has several exercises that count as one session.
  final bool combinesExercises;

  int get movementDone => movement.length;
  int get speechDone => speech.length;
  int get done => movementDone + speechDone;
  int get goal => movementGoal + speechGoal;

  int get movementLeft => _left(movementDone, movementGoal);
  int get speechLeft => _left(speechDone, speechGoal);

  static int _left(int done, int goal) => done >= goal ? 0 : goal - done;

  bool get reachedMovement => movementGoal > 0 && movementLeft == 0;
  bool get reachedSpeech => speechGoal > 0 && speechLeft == 0;
}
