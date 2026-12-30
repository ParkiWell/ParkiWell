import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/feature_flags.dart';
import 'motion_pose_bridge.dart';

/// Stored with every result. The account compares a summary only with results of
/// the same version, so a change to a score needs a new one.
const String motionCoachEngineVersion = '0.5.0';
const bool motionCoachEnabled = bool.fromEnvironment(
  'PARKIWELL_MOTION_COACH',
  defaultValue: true,
);

/// Whether the motion coach should be offered right now: the compile-time
/// switch AND the remote kill switch's last cached value. Offline devices
/// keep whichever value they last fetched, so availability never depends on
/// connectivity.
bool get motionCoachAvailable =>
    motionCoachEnabled &&
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) &&
    FeatureFlags.shared.isEnabled(FeatureFlags.motionCoachKey);

String get motionPoseRuntime {
  if (Platform.isAndroid) {
    return 'mediapipe_tasks_android_0.10.35';
  }
  if (Platform.isIOS) {
    return 'mediapipe_tasks_ios_0.10.21';
  }
  return 'mediapipe_tasks_test';
}

/// Build the offline analyzer template from the exercise's vendored
/// `exercise-template.v1` asset.
///
/// Everything measured (template version, primary signal, required
/// landmarks, reference range and tempo, confidence policy) comes from the
/// asset, which is a generated artifact of the engine repo. Only the pose
/// contract and orientation are substituted with the app's own runtime
/// constants: the templates name the engine's capture model, while this
/// device streams the vendored `pose_landmarker_lite`, and the engine's
/// exact-equality contract check would otherwise refuse every recording.
/// [MotionReferenceLibrary] puts the reference range on the scale of the
/// device model.
ExerciseTemplate motionCoachTemplateFromJson(Map<String, Object?> json) {
  final ExerciseTemplate parsed = ExerciseTemplate.fromJson(json);
  if (parsed.poseContract.coordinateSpace != 'mediapipe_world_3d') {
    // Never substitute across coordinate spaces: angles measured in another
    // space are not comparable to what this device produces.
    throw FormatException(
      'template ${parsed.exerciseId} uses unsupported coordinate space '
      '${parsed.poseContract.coordinateSpace}',
    );
  }
  return ExerciseTemplate(
    schemaVersion: parsed.schemaVersion,
    templateVersion: parsed.templateVersion,
    exerciseId: parsed.exerciseId,
    poseContract: const PoseModelContract(
      runtime: 'mediapipe_tasks',
      model: motionPoseModelName,
      version: motionPoseModelVersion,
      coordinateSpace: 'mediapipe_world_3d',
    ),
    allowedOrientations: const <String>{'portrait'},
    primarySignal: parsed.primarySignal,
    requiredLandmarks: parsed.requiredLandmarks,
    referenceRomDeg: parsed.referenceRomDeg,
    referenceTempoS: parsed.referenceTempoS,
    confidencePolicy: parsed.confidencePolicy,
  );
}

class MotionCoachAnalyzer {
  const MotionCoachAnalyzer();

  /// [template] is the exercise's raw `exercise-template.v1` document, as
  /// loaded by `MotionReferenceLibrary.templateFor`. Passing the JSON keeps
  /// the request isolate-sendable. [usualRomDeg] is the range that the
  /// person usually reaches, for [buildSessionReport].
  Future<MotionAnalysisResult> analyze({
    required List<PoseFrame> frames,
    required int width,
    required int height,
    required Map<String, Object?> template,
    double? usualRomDeg,
    String? runtime,
  }) {
    final String device = runtime ?? motionPoseRuntime;
    return Isolate.run(
      () => analyzeMotion(
        frames: frames,
        width: width,
        height: height,
        template: template,
        usualRomDeg: usualRomDeg,
        runtime: device,
      ),
    );
  }
}

/// Compare [frames] with the reference in [template] on the current isolate.
MotionAnalysisResult analyzeMotion({
  required List<PoseFrame> frames,
  required int width,
  required int height,
  required Map<String, Object?> template,
  required String runtime,
  double? usualRomDeg,
}) {
  final PoseStream stream = PoseStream(
    schemaVersion: 'pose-stream.v1',
    engineVersion: motionCoachEngineVersion,
    poseModel: PoseModelContract(
      runtime: runtime,
      model: motionPoseModelName,
      version: motionPoseModelVersion,
      coordinateSpace: 'mediapipe_world_3d',
    ),
    camera: CameraContract(
      orientation: 'portrait',
      mirrored: false,
      width: width,
      height: height,
    ),
    frames: frames,
  );
  return MotionAnalysisResult.fromComparison(
    compareToReference(frames: frames, template: template),
    usualRomDeg: usualRomDeg,
    document: analyzePoseStream(
      stream,
      motionCoachTemplateFromJson(template),
      engineVersion: motionCoachEngineVersion,
    ),
  );
}

class MotionAnalysisResult {
  const MotionAnalysisResult({
    required this.document,
    required this.sessionConfidence,
    required this.reasonCodes,
    required this.flags,
    required this.coverage,
    required this.repCount,
    required this.rangeDegrees,
    required this.rangePercentOfReference,
    required this.comparison,
    required this.report,
  });

  /// Build the result from the per-repetition comparison.
  ///
  /// The numbers come from [comparison], which leaves out movements that do
  /// not look like the exercise. [document] keeps the raw engine output for
  /// diagnostics and supplies the flags.
  factory MotionAnalysisResult.fromComparison(
    MovementComparison comparison, {
    required AnalysisDocument document,
    double? usualRomDeg,
  }) {
    final bool insufficient =
        comparison.confidence == ConfidenceLevel.insufficient;
    final double? range = comparison.rangeRatio;
    return MotionAnalysisResult(
      document: document,
      sessionConfidence: comparison.confidence.name,
      reasonCodes: <String>[
        for (final ReasonCode reason in comparison.reasons) reason.serialized,
        if (comparison.match == ExerciseMatch.different)
          DiscardReason.differentMovement.code,
      ],
      flags: List<String>.from(document['flags']! as List<Object?>),
      coverage: comparison.coverage,
      repCount: insufficient ? null : comparison.repetitions.length,
      rangeDegrees: range == null ? null : range * comparison.reference.romDeg,
      rangePercentOfReference: range == null ? null : 100 * range,
      comparison: comparison,
      report: buildSessionReport(comparison, usualRomDeg: usualRomDeg),
    );
  }

  final AnalysisDocument document;
  final String sessionConfidence;
  final List<String> reasonCodes;
  final List<String> flags;
  final double coverage;
  final int? repCount;
  final double? rangeDegrees;
  final double? rangePercentOfReference;

  /// Per-repetition measurements against the reference.
  final MovementComparison comparison;

  /// The written feedback for this recording, with its evidence.
  final SessionReport report;

  bool get needsSetupHelp =>
      sessionConfidence == 'insufficient' || repCount == null || repCount == 0;
}
