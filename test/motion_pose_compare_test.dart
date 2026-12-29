import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_pose_compare.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<Offset> mirrored(List<Offset> pose) => <Offset>[
    for (final Offset point in pose) Offset(1 - point.dx, point.dy),
  ];

  for (final MotionExerciseDefinition exercise in measurableExercises) {
    test('${exercise.exerciseId} lines up with a mirrored picture', () async {
      final Map<String, List<Offset>> poses = await MotionReferenceLibrary()
          .loadGuidePoses();
      final List<Offset> guide = poses[exercise.exerciseId]!;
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
