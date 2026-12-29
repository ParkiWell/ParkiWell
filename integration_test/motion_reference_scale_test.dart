import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';

/// A person who moves exactly like the exercise video has to reach about 100
/// percent of the guide. The video itself is the exact copy.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final String id in const <String>[
    'seated_bilateral_lateral_arm_raise',
    'seated_bilateral_forward_reach',
    'seated_bilateral_elbow_flexion',
    'sit_to_stand',
    'standing_hip_flexion',
  ]) {
    testWidgets('$id matches its own video', (tester) async {
      final MotionExerciseDefinition exercise = motionExerciseById(id);
      final ByteData data = await rootBundle.load(exercise.demoVideoAsset!);
      final File file = File('${Directory.systemTemp.path}/$id.mp4');
      await file.writeAsBytes(Uint8List.sublistView(data));
      addTearDown(file.delete);

      final MotionVideoAnalysisEvent last = await MotionVideoAnalyzer()
          .analyze(file.path)
          .last;
      final MotionVideoAnalysis video =
          (last as MotionVideoAnalysisCompleted).analysis;
      final MotionAnalysisResult result = await const MotionCoachAnalyzer()
          .analyze(
            frames: video.framesFor(exercise.engineSpec),
            width: video.width,
            height: video.height,
            template: await MotionReferenceLibrary().templateFor(id),
          );

      expect(result.repCount, greaterThan(0));
      expect(result.rangePercentOfReference, inInclusiveRange(92, 108));
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
