import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_pose_compare.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final Map<String, Object?> poses =
      (jsonDecode(File('test/fixtures/guide-poses.v1.json').readAsStringSync())
              as Map<String, Object?>)['poses']!
          as Map<String, Object?>;

  /// The most telling pose of the exercise, as 33 pairs in thousandths.
  List<Offset> guidePose(MotionExerciseDefinition exercise) {
    final List<int> flat = (poses[exercise.exerciseId]! as List<Object?>)
        .cast<int>();
    return <Offset>[
      for (int i = 0; i < 66; i += 2)
        Offset(flat[i] / 1000, flat[i + 1] / 1000),
    ];
  }

  List<Offset> mirrored(List<Offset> pose) => <Offset>[
    for (final Offset point in pose) Offset(1 - point.dx, point.dy),
  ];

  for (final MotionExerciseDefinition exercise in measurableExercises) {
    test('${exercise.exerciseId} lines up with a mirrored picture', () {
      final List<Offset> guide = guidePose(exercise);
      for (final List<Offset> you in <List<Offset>>[guide, mirrored(guide)]) {
        final (List<Offset> person, List<Offset> target) = alignedPoses(
          you: you,
          guide: guide,
          exercise: exercise,
        );
        for (final int joint in exercise.activeLandmarks) {
          expect((person[joint] - target[joint]).distance, closeTo(0, 0.02));
        }
      }
    });
  }
}
