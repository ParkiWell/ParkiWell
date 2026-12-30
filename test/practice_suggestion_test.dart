import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/practice_suggestion.dart';
import 'package:parkiwell/services/practice_week.dart';
import 'package:parkiwell/state/practice_log.dart';

void main() {
  final catalog = PracticeLog();

  Map<String, dynamic> exercise(String id, DateTime at) => {
    'type': 'physical',
    'video_id': motionVideoId('check:$id'),
    'title': 'x',
    'completed_at': at.toIso8601String(),
  };
  Map<String, dynamic> video(String id, DateTime at) => {
    'type': 'speech',
    'video_id': id,
    'title': 'x',
    'completed_at': at.toIso8601String(),
  };

  PracticeSuggestion? suggest(
    CareFocus? first, {
    List<Map<String, dynamic>> sessions = const [],
    bool coach = true,
  }) => suggestPractice(
    sessions: sessions,
    priorities: Priorities(chosen: {?first}, first: first),
    isCoachAvailable: coach,
    movementVideos: catalog.suggestedExerciseVideos,
    speechVideos: catalog.suggestedSpeechVideos,
  );

  test('the list has every measurable seated exercise and no other', () {
    expect(suggestedExercises.toSet(), {
      for (final exercise in measurableExercises)
        if (exercise.posture == MotionExercisePosture.seated) exercise,
    });
    expect(suggestedExercises, hasLength(10));
  });

  test('each exercise has its turn before one comes again', () {
    final sessions = <Map<String, dynamic>>[];
    final order = <String>[];
    for (var day = 1; day <= 21; day++) {
      final id = suggestExercise(sessions).exercise.exerciseId;
      order.add(id);
      sessions.add(exercise(id, DateTime(2026, 12, day, 9)));
    }
    expect(order.take(10).toSet(), hasLength(10));
    expect(order.sublist(10, 20), order.sublist(0, 10));
    expect(order.last, order.first);
  });

  test('the exercise done longest ago comes after the new ones', () {
    final all = [
      for (final (index, item) in suggestedExercises.indexed)
        exercise(item.exerciseId, DateTime(2026, 12, 10 + index)),
    ];
    // A second session moves the first one to the end.
    all.add(
      exercise(suggestedExercises.first.exerciseId, DateTime(2026, 12, 28)),
    );
    final next = suggestExercise(all);
    expect(next.exercise, suggestedExercises[1]);
    expect(next.lastDone, DateTime(2026, 12, 11));
    // The order of the records does not matter, and neither does a routine.
    expect(
      suggestExercise([
        {...exercise('x', DateTime(2027)), 'video_id': 'motion:full_body'},
        ...all.reversed,
      ]).exercise,
      suggestedExercises[1],
    );
  });

  test('Motion Coach offers an exercise once it was used, and names the last '
      'one of today', () {
    final now = DateTime(2026, 12, 23, 18);
    final walk = {
      ...exercise('x', DateTime(2026, 12, 23, 12)),
      'video_id': motionVideoId(otherMovementId('Walk')),
      'title': 'Walk',
    };
    expect(coachPracticeOf([walk], now), (next: null, doneToday: null));

    Map<String, dynamic> done(MotionExerciseDefinition item, DateTime at) => {
      ...exercise(item.exerciseId, at),
      'title': 'Motion Coach: ${item.title}',
    };
    final [first, second, third, ...] = suggestedExercises;
    expect(
      coachPracticeOf([
        done(second, DateTime(2026, 12, 23, 10)),
        done(first, DateTime(2026, 12, 23, 9)),
        done(third, DateTime(2026, 12, 22, 20)),
        walk,
      ], now),
      (next: suggestedExercises[3], doneToday: second.shortTitle),
    );
  });

  test('speech leads only for a person who put it first', () {
    for (final first in [null, ...CareFocus.values]) {
      final suggestion = suggest(first);
      expect(
        suggestion,
        first == CareFocus.speech
            ? isA<VideoSuggestion>().having((v) => v.isSpeech, 'speech', isTrue)
            : isA<ExerciseSuggestion>(),
      );
    }
  });

  test('a talk about speech is never the suggestion', () {
    final sessions = <Map<String, dynamic>>[];
    final suggested = <String>{};
    for (var i = 0; i < 24; i++) {
      final next = suggest(CareFocus.speech, sessions: sessions);
      final id = (next! as VideoSuggestion).videoId;
      suggested.add(id);
      sessions.add(video(id, DateTime(2026, 12, 1, i)));
    }
    final words = [
      for (final id in suggested) catalog.speeches[id]!.take(2).join(' '),
    ];
    expect(words, isNotEmpty);
    for (final text in words) {
      expect(
        text.toLowerCase(),
        isNot(matches(r'\b(talk|overview|introduct\w+|discussion|movement)\b')),
      );
    }
  });

  test('without Motion Coach a chair video stands in for the exercise', () {
    final next = suggest(null, coach: false)! as VideoSuggestion;
    expect(next.isSpeech, isFalse);
    final entry = catalog.exercises[next.videoId]!;
    expect(describesChair(entry.first, entry[1]), isTrue);
    expect(entry.first, 'Seated Workout');
  });

  test('videos go by use, then length, then title', () {
    const videos = {
      'long': ['A long one', '', '35:00', ''],
      'none': ['A one without a length', '', '', ''],
      'b': ['B', '', '10:00', ''],
      'a': ['A', '', '10:30', ''],
      'short': ['Z', '', '5:00', ''],
    };
    final at = DateTime(2026, 12, 1);
    expect(videosByUse(videos, const []), ['short', 'a', 'b', 'long', 'none']);
    expect(videosByUse(videos, [video('short', at), video('short', at)]), [
      'a',
      'b',
      'long',
      'none',
      'short',
    ]);
  });
}
