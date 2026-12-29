import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';

/// The detailed analysis has to work for whatever exercise a person recorded,
/// so every catalog entry goes through the same analyzer the screen uses.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MotionReferenceLibrary library = MotionReferenceLibrary();

  Future<MotionAnalysisResult> analyze(
    List<PoseFrame> frames,
    String exerciseId,
  ) async => const MotionCoachAnalyzer().analyze(
    frames: frames,
    width: 480,
    height: 640,
    runtime: 'mediapipe_tasks_test',
    template: await library.templateFor(exerciseId),
  );

  for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
    test('${exercise.exerciseId} gets a full report', () async {
      final MotionAnalysisResult result = await analyze(
        _analytic(exercise.exerciseId),
        exercise.exerciseId,
      );
      expect(result.needsSetupHelp, isFalse);
      expect(result.repCount, greaterThanOrEqualTo(3));
      expect(result.report!.hasMeasurements, isTrue);
      expect(result.report!.repetitions, hasLength(result.repCount!));
      expect(result.report!.plainText.split(' ').length, greaterThan(150));
      expect(result.comparison!.match, ExerciseMatch.match);
      final Map<String, Object?> template = await library.templateFor(
        exercise.exerciseId,
      );
      expect(
        result.report!.provenance,
        (template['review']! as Map<String, Object?>)['status'] == 'measured'
            ? ReferenceProvenance.measuredFootage
            : ReferenceProvenance.draftModel,
      );
    });
  }

  test('a different exercise is refused with an explanation', () async {
    final MotionAnalysisResult result = await analyze(
      _replay('seated_bilateral_elbow_flexion', 'nia'),
      'seated_bilateral_lateral_arm_raise',
    );
    expect(result.needsSetupHelp, isTrue);
    expect(result.rangeDegrees, isNull);
    expect(result.reasonCodes, contains('different_movement'));
    expect(result.report!.plainText, contains('elbow bends'));
  });
}

Object? _fixture(String name) => jsonDecode(
  utf8.decode(gzip.decode(File('test/fixtures/$name').readAsBytesSync())),
);

final Map<String, Object?> _replays =
    (_fixture('motion-replays.v1.json.gz')!
            as Map<String, Object?>)['exercises']!
        as Map<String, Object?>;

List<PoseFrame> _replay(String exerciseId, String source) => <PoseFrame>[
  for (final Object? value
      in ((_replays[exerciseId]! as Map<String, Object?>)[source]!
              as Map<String, Object?>)['frames']!
          as List<Object?>)
    _frame(
      (value! as List<Object?>)[0]! as int,
      ((value as List<Object?>)[1]! as List<Object?>).cast<num>(),
      stride: 4,
      scale: 10000,
    ),
];

List<PoseFrame> _analytic(String exerciseId) {
  if (_replays.containsKey(exerciseId)) return _replay(exerciseId, 'synthetic');
  final Map<String, Object?> expanded =
      _fixture('expanded_motion_exercises.v1.json.gz')! as Map<String, Object?>;
  final List<Object?> cycles =
      (expanded[exerciseId]! as Map<String, Object?>)['cycles']!
          as List<Object?>;
  final List<PoseFrame> frames = <PoseFrame>[];
  for (int index = 0; index < 4; index++) {
    for (final Object? frame
        in cycles[index % cycles.length]! as List<Object?>) {
      frames.add(
        _frame(
          frames.length * 50,
          (frame! as List<Object?>).cast<num>(),
          stride: 3,
          scale: 1,
        ),
      );
    }
  }
  return frames;
}

PoseFrame _frame(
  int timestampMs,
  List<num> points, {
  required int stride,
  required double scale,
}) => PoseFrame(
  timestampMs: timestampMs,
  landmarks: List<PoseLandmark>.generate(33, (int index) {
    final int offset = index * stride;
    return PoseLandmark(
      position: Vector3(
        points[offset] / scale,
        points[offset + 1] / scale,
        points[offset + 2] / scale,
      ),
      visibility: stride == 4 ? points[offset + 3] / 1000 : 1,
    );
  }),
);
