import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/services/practice_week.dart';

void main() {
  // December 23, 2026 is a Wednesday, and its week starts on December 21.
  final now = DateTime(2026, 12, 23, 18);

  Map<String, dynamic> session(
    DateTime at, {
    String type = 'physical',
    String videoId = 'AZV3_NfcpVs',
    String title = 'Session',
  }) => {
    'type': type,
    'video_id': videoId,
    'title': title,
    'completed_at': at.toIso8601String(),
  };

  Map<String, dynamic> exercise(DateTime at, MotionExerciseDefinition what) =>
      session(
        at,
        videoId: motionVideoId('check:${what.exerciseId}'),
        title: 'Motion coach: ${what.title}',
      );

  PracticeWeek week(List<Map<String, dynamic>> sessions, {DateTime? at}) =>
      PracticeWeek.of(sessions, movementGoal: 3, speechGoal: 2, now: at ?? now);

  test('exercises of one day count together as one session', () {
    final result = week([
      exercise(DateTime(2026, 12, 21, 9), seatedArmRaiseExercise),
      exercise(DateTime(2026, 12, 21, 9, 6), seatedForwardReachExercise),
      exercise(DateTime(2026, 12, 21, 19), seatedArmRaiseExercise),
      exercise(DateTime(2026, 12, 22, 9), seatedHeelRaiseExercise),
    ]);
    expect(result.movement, [
      DateTime(2026, 12, 21, 9),
      DateTime(2026, 12, 22, 9),
    ]);
    expect(result.movementLeft, 1);
  });

  test('a routine and a video count as one each, beside the exercises', () {
    final day = DateTime(2026, 12, 21);
    DateTime at(int hour) => DateTime(day.year, day.month, day.day, hour);
    final result = week([
      exercise(at(9), seatedArmRaiseExercise),
      exercise(at(10), seatedHeelRaiseExercise),
      session(
        at(11),
        videoId: motionVideoId('seated_foundation'),
        title: 'Motion coach: Seated foundation',
      ),
      session(at(12)),
      session(at(13)),
      session(at(14), type: 'speech', videoId: 'dzKy4vKp5_I'),
    ]);
    expect(result.movementDone, 4);
    expect(result.speechDone, 1);
    expect(result.reachedMovement, isTrue);
    expect(result.reachedSpeech, isFalse);
  });

  test('every exercise done without the camera is a single exercise', () {
    for (final what in motionExerciseCatalog) {
      final result = week([
        exercise(DateTime(2026, 12, 21, 9), seatedArmRaiseExercise),
        session(
          DateTime(2026, 12, 21, 10),
          videoId: motionVideoId(manualExerciseId(what)),
          title: 'Motion coach: ${what.shortTitle}',
        ),
      ]);
      expect(result.movementDone, 1, reason: what.exerciseId);
    }
  });

  test('each walk or class that someone names counts as one', () {
    final named = [
      for (final (index, name) in ['Walk', 'walk ', 'Marching'].indexed)
        session(
          DateTime(2026, 12, 21, 10 + index),
          videoId: motionVideoId(otherMovementId(name)),
          title: name,
        ),
    ];
    // "Marching" is also the name of an exercise. The person wrote it here.
    expect(named.map(motionExerciseOf), everyElement(isNull));
    expect(named.map(isOtherMovement), everyElement(isTrue));
    expect(week(named).movementDone, 3);
    expect(week(named).combinesExercises, isFalse);

    final ids = [for (final entry in named) '${entry['video_id']}'];
    // The account stores 32 characters, and backup files know this prefix.
    expect(ids, everyElement(matches(RegExp(r'^motion:other:.{1,19}$'))));
    expect(ids[0], ids[1]);
    expect(ids[0], isNot(ids[2]));
    expect(
      isOtherMovement(exercise(DateTime(2026, 12, 21), seatedArmRaiseExercise)),
      isFalse,
    );
  });

  test('a talk about speech is no practice toward the goal', () {
    final sessions = [
      for (final id in [...speechTalks, 'dzKy4vKp5_I'])
        session(DateTime(2026, 12, 21, 10), type: 'speech', videoId: id),
    ];
    expect(speechTalks, hasLength(6));
    expect(week(sessions).speechDone, 1);
  });

  test('a week knows when exercises of one day became one session', () {
    final first = exercise(DateTime(2026, 12, 21, 9), seatedArmRaiseExercise);
    final sameDay = exercise(
      DateTime(2026, 12, 21, 10),
      seatedHeelRaiseExercise,
    );
    final otherDay = exercise(DateTime(2026, 12, 22), seatedHeelRaiseExercise);
    expect(week([first, otherDay]).combinesExercises, isFalse);
    expect(week([first, sameDay]).combinesExercises, isTrue);
  });

  test('only Monday to Sunday of this week counts', () {
    final sessions = [
      session(DateTime(2026, 12, 20, 23, 59)),
      session(DateTime(2026, 12, 21)),
      session(DateTime(2026, 12, 27, 23, 59)),
      session(DateTime(2026, 12, 28)),
      {'type': 'physical', 'video_id': 'x', 'completed_at': 'soon'},
    ];
    expect(week(sessions).movementDone, 2);
    expect(week(sessions, at: DateTime(2026, 12, 28, 1)).movementDone, 1);
  });

  test('a week starts at midnight, also after the clocks changed', () {
    for (var day = 1; day <= 400; day++) {
      final start = PracticeWeek.startOf(DateTime(2026, 1, day, 15));
      expect((start.weekday, start.hour), (DateTime.monday, 0));
    }
  });

  test('no goal is never a reached goal', () {
    const none = PracticeWeek();
    expect((none.reachedMovement, none.movementLeft), (false, 0));
  });

  test('every exercise is known by each id and title it was saved with', () {
    for (final what in motionExerciseCatalog) {
      for (final id in ['check:', 'single_']) {
        final videoId = motionVideoId('$id${what.exerciseId}');
        expect(videoId.length, lessThanOrEqualTo(32));
        expect(
          motionExerciseOf(session(now, videoId: videoId)),
          what.exerciseId,
        );
      }
      expect(
        motionExerciseOf(
          session(
            now,
            videoId: 'motion:x',
            title: 'Motion Coach: ${what.title}',
          ),
        ),
        what.exerciseId,
      );
    }
    expect(
      motionExerciseOf(session(now, videoId: motionVideoId('full_body'))),
      isNull,
    );
  });
}
