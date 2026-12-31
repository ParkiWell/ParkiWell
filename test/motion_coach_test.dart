import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test(
    'analysis abstains instead of inventing metrics for missing poses',
    () async {
      final List<PoseFrame> frames = List<PoseFrame>.generate(
        30,
        (int index) => PoseFrame(timestampMs: index * 60, landmarks: null),
      );

      final MotionAnalysisResult result = await const MotionCoachAnalyzer()
          .analyze(
            frames: frames,
            width: 480,
            height: 640,
            runtime: 'mediapipe_tasks_test',
            template: await MotionReferenceLibrary().templateFor(
              'seated_bilateral_lateral_arm_raise',
            ),
          );

      expect(result.needsSetupHelp, isTrue);
      expect(result.sessionConfidence, 'insufficient');
      expect(result.repCount, isNull);
      expect(result.flags, contains('low_coverage'));
    },
  );

  test('analysis handles an immediately finished empty recording', () async {
    final MotionAnalysisResult result = await const MotionCoachAnalyzer()
        .analyze(
          frames: const <PoseFrame>[],
          width: 480,
          height: 640,
          runtime: 'mediapipe_tasks_test',
          template: await MotionReferenceLibrary().templateFor(
            'seated_bilateral_lateral_arm_raise',
          ),
        );

    expect(result.needsSetupHelp, isTrue);
    expect(result.sessionConfidence, 'insufficient');
    expect(result.repCount, isNull);
  });
}
