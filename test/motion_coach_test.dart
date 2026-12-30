import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('assessFraming', () {
    test('a leg exercise reports lower-body framing separately', () {
      final MotionPoseDetection detection = _detection(timestampMs: 0);
      final List<MotionPoseLandmark> normalized = List<MotionPoseLandmark>.of(
        detection.normalizedLandmarks!,
      );
      // Hide the left ankle only: upper-body framing is perfect, but a
      // standing leg exercise cannot be measured.
      normalized[27] = const MotionPoseLandmark(
        x: 0.4,
        y: 1.4,
        z: 0,
        visibility: 0.1,
        presence: 0.1,
      );
      final MotionPoseDetection cropped = MotionPoseDetection(
        timestampMs: 0,
        normalizedLandmarks: normalized,
        worldLandmarks: detection.worldLandmarks,
        inferenceMs: 8,
        poseCount: 1,
      );
      final List<int> legLandmarks = framingLandmarksFor(
        exerciseSpecById('standing_side_leg_raise'),
      );

      // Without exercise context the crop is invisible; with it, the
      // status names the actual problem instead of "show more body".
      expect(assessFraming(cropped), MotionFramingStatus.ready);
      expect(
        assessFraming(cropped, additionalLandmarks: legLandmarks),
        MotionFramingStatus.showLowerBody,
      );
      expect(hiddenBodyPart(cropped), isNull);
      expect(
        hiddenBodyPart(cropped, additionalLandmarks: legLandmarks),
        MotionBodyPart.feet,
      );
    });

    test('tells an unclear part from one outside the picture', () {
      MotionPoseDetection withHand(double y) {
        final MotionPoseDetection whole = _detection(timestampMs: 0);
        return MotionPoseDetection(
          timestampMs: 0,
          normalizedLandmarks: <MotionPoseLandmark>[
            for (final (int index, MotionPoseLandmark mark)
                in whole.normalizedLandmarks!.indexed)
              index == 15 ? _landmark(0.24, y, false) : mark,
          ],
          worldLandmarks: whole.worldLandmarks,
          inferenceMs: 8,
          poseCount: 1,
        );
      }

      for (final (double y, bool unclear) in <(double, bool)>[
        (0.5, true),
        // Just cut off, which the framing check itself tolerates.
        (1.03, false),
        (1.3, false),
      ]) {
        expect(
          hiddenBodyPart(withHand(y), additionalLandmarks: const <int>[15]),
          MotionBodyPart.hands,
        );
        expect(
          isBodyPartUnclear(withHand(y), additionalLandmarks: const <int>[15]),
          unclear,
        );
      }
      expect(isBodyPartUnclear(_detection(timestampMs: 0)), isFalse);
    });

    test('distinguishes missing, cropped, and distant framing', () {
      expect(
        assessFraming(MotionPoseDetection.empty(timestampMs: 0)),
        MotionFramingStatus.lookingForPerson,
      );
      expect(
        assessFraming(_detection(timestampMs: 60, visible: false)),
        MotionFramingStatus.showMoreBody,
      );
      expect(
        assessFraming(_detection(timestampMs: 120, closeEnough: false)),
        MotionFramingStatus.moveCloser,
      );
      expect(
        assessFraming(
          MotionPoseDetection(
            timestampMs: 180,
            normalizedLandmarks: _detection(
              timestampMs: 180,
            ).normalizedLandmarks,
            worldLandmarks: null,
            inferenceMs: 8,
            poseCount: 2,
          ),
        ),
        MotionFramingStatus.multiplePeople,
      );
    });
  });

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

  test('parses per-repetition evidence from the vendored engine', () {
    final List<double> signal = <double>[
      10,
      30,
      50,
      70,
      90,
      70,
      50,
      30,
      10,
      26,
      42,
      58,
      74,
      58,
      42,
      26,
      10,
      22,
      34,
      46,
      58,
      46,
      34,
      22,
      10,
    ];
    final AnalysisDocument document = analyzeSession(
      features: <String, List<double>>{
        'arm_elevation_mean': signal,
        'arm_elevation_l': signal,
        'arm_elevation_r': signal,
      },
      timestampsMs: <int>[
        for (int index = 0; index < signal.length; index += 1) index * 100,
      ],
      coverage: CoverageAssessment(
        level: ConfidenceLevel.high,
        coverage: 1,
        validFrames: signal.length,
        totalFrames: signal.length,
        reasons: const <ReasonCode>[],
      ),
      spec: exerciseSpecById('seated_bilateral_lateral_arm_raise'),
      templateVersion: 1,
      referenceRomDeg: 80,
      referenceTempoS: 0.8,
      engineVersion: 'test',
      provenance: const <String, Object?>{},
    );

    final MotionAnalysisResult result = MotionAnalysisResult.fromDocument(
      document,
      referenceRomDegrees: 80,
      referenceTempoSeconds: 0.8,
    );

    expect(result.repCount, 3);
    expect(result.repetitions, hasLength(3));
    expect(result.repetitions.first.romDegrees, closeTo(80, 1e-9));
    expect(result.repetitions.last.romDegrees, closeTo(48, 1e-9));
    expect(result.amplitudeSequenceLastFirstRatio, closeTo(0.6, 1e-9));
    expect(
      result.sequenceSummary,
      contains('first complete movement measured 80°'),
    );
    expect(result.sequenceSummary, contains('last measured 48°'));
  });
}

MotionPoseDetection _detection({
  required int timestampMs,
  bool visible = true,
  bool closeEnough = true,
  int poseCount = 1,
}) {
  final List<MotionPoseLandmark> normalized = List<MotionPoseLandmark>.generate(
    33,
    (_) => MotionPoseLandmark(
      x: 0.5,
      y: 0.5,
      z: 0,
      visibility: visible ? 1 : 0,
      presence: visible ? 1 : 0,
    ),
  );
  normalized[0] = _landmark(0.5, 0.14, visible);
  normalized[11] = _landmark(closeEnough ? 0.34 : 0.48, 0.34, visible);
  normalized[12] = _landmark(closeEnough ? 0.66 : 0.52, 0.34, visible);
  normalized[15] = _landmark(0.24, 0.55, visible);
  normalized[16] = _landmark(0.76, 0.55, visible);
  normalized[23] = _landmark(0.4, closeEnough ? 0.66 : 0.42, visible);
  normalized[24] = _landmark(0.6, closeEnough ? 0.66 : 0.42, visible);
  final List<MotionPoseLandmark> world = List<MotionPoseLandmark>.generate(
    33,
    (int index) => MotionPoseLandmark(
      x: normalized[index].x,
      y: normalized[index].y,
      z: 0,
      visibility: normalized[index].visibility,
      presence: normalized[index].presence,
    ),
  );
  return MotionPoseDetection(
    timestampMs: timestampMs,
    normalizedLandmarks: normalized,
    worldLandmarks: world,
    inferenceMs: 8,
    poseCount: poseCount,
  );
}

MotionPoseLandmark _landmark(double x, double y, bool visible) {
  return MotionPoseLandmark(
    x: x,
    y: y,
    z: 0,
    visibility: visible ? 1 : 0,
    presence: visible ? 1 : 0,
  );
}
