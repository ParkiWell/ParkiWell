import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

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
  /// the request isolate-sendable. [usualRangeRatio] is the range that the
  /// person usually reaches, for [buildSessionReport].
  Future<MotionAnalysisResult> analyze({
    required List<PoseFrame> frames,
    required int width,
    required int height,
    required Map<String, Object?> template,
    double? usualRangeRatio,
    String? runtime,
  }) {
    final String device = runtime ?? motionPoseRuntime;
    return Isolate.run(
      () => analyzeMotion(
        frames: frames,
        width: width,
        height: height,
        template: template,
        usualRangeRatio: usualRangeRatio,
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
  double? usualRangeRatio,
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
    usualRangeRatio: usualRangeRatio,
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
    required this.durationSeconds,
    required this.repCount,
    required this.rangeDegrees,
    required this.rangePercentOfReference,
    required this.tempoSeconds,
    required this.sideRangeRatio,
    required this.amplitudeSequenceLastFirstRatio,
    required this.repetitions,
    required this.referenceRomDegrees,
    required this.referenceTempoSeconds,
    this.comparison,
    this.report,
  });

  /// Build the result from the per-repetition comparison.
  ///
  /// The numbers come from [comparison], which leaves out movements that do
  /// not look like the exercise. [document] keeps the raw engine output for
  /// diagnostics and supplies the flags.
  factory MotionAnalysisResult.fromComparison(
    MovementComparison comparison, {
    required AnalysisDocument document,
    double? usualRangeRatio,
  }) {
    final bool insufficient =
        comparison.confidence == ConfidenceLevel.insufficient;
    final double? range = comparison.rangeRatio;
    final (double, double)? sides = comparison.sideRangesDeg;
    final List<RepetitionComparison> reps = comparison.repetitions;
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
      durationSeconds: comparison.durationS,
      repCount: insufficient ? null : reps.length,
      rangeDegrees: range == null ? null : range * comparison.reference.romDeg,
      rangePercentOfReference: range == null ? null : 100 * range,
      tempoSeconds: comparison.durationPerRepetitionS,
      sideRangeRatio: sides == null
          ? null
          : math.min(sides.$1, sides.$2) / math.max(sides.$1, sides.$2),
      amplitudeSequenceLastFirstRatio: reps.length < 3
          ? null
          : reps.last.romDeg / reps.first.romDeg,
      repetitions: <MotionRepObservation>[
        for (final RepetitionComparison rep in reps)
          MotionRepObservation.fromComparison(rep, comparison.confidence),
      ],
      referenceRomDegrees: comparison.reference.romDeg,
      referenceTempoSeconds: comparison.reference.tempoS,
      comparison: comparison,
      report: buildSessionReport(comparison, usualRangeRatio: usualRangeRatio),
    );
  }

  factory MotionAnalysisResult.fromDocument(
    AnalysisDocument document, {
    required double referenceRomDegrees,
    required double referenceTempoSeconds,
  }) {
    final Map<String, Object?> session =
        document['session']! as Map<String, Object?>;
    final Map<String, Object?> metrics =
        document['metrics']! as Map<String, Object?>;
    final Map<String, Object?> repCountMetric =
        metrics['rep_count']! as Map<String, Object?>;
    final Map<String, Object?> range =
        metrics['rom_pct']! as Map<String, Object?>;
    final Map<String, Object?> tempo =
        metrics['tempo_s']! as Map<String, Object?>;
    final Map<String, Object?> side =
        metrics['symmetry_lr_rom_ratio']! as Map<String, Object?>;
    final Map<String, Object?>? sequence =
        metrics['amplitude_sequence_last_first_ratio'] as Map<String, Object?>?;
    final List<MotionRepObservation> repetitions =
        (metrics['repetitions'] as List<Object?>? ?? const <Object?>[])
            .map(
              (Object? value) => MotionRepObservation.fromDocument(
                value! as Map<String, Object?>,
              ),
            )
            .toList(growable: false);
    final double? rangePercent = (range['median'] as num?)?.toDouble();

    return MotionAnalysisResult(
      document: document,
      sessionConfidence: session['confidence']! as String,
      reasonCodes: List<String>.from(session['reason_codes']! as List<Object?>),
      flags: List<String>.from(document['flags']! as List<Object?>),
      coverage: (session['coverage']! as num).toDouble(),
      durationSeconds: (session['duration_s']! as num).toDouble(),
      repCount: (repCountMetric['value'] as num?)?.toInt(),
      rangeDegrees: rangePercent == null
          ? null
          : rangePercent * referenceRomDegrees / 100,
      rangePercentOfReference: rangePercent,
      tempoSeconds: (tempo['median'] as num?)?.toDouble(),
      sideRangeRatio: (side['value'] as num?)?.toDouble(),
      amplitudeSequenceLastFirstRatio: (sequence?['value'] as num?)?.toDouble(),
      repetitions: repetitions,
      referenceRomDegrees: referenceRomDegrees,
      referenceTempoSeconds: referenceTempoSeconds,
    );
  }

  final AnalysisDocument document;
  final String sessionConfidence;
  final List<String> reasonCodes;
  final List<String> flags;
  final double coverage;
  final double durationSeconds;
  final int? repCount;
  final double? rangeDegrees;
  final double? rangePercentOfReference;
  final double? tempoSeconds;
  final double? sideRangeRatio;
  final double? amplitudeSequenceLastFirstRatio;
  final List<MotionRepObservation> repetitions;
  final double referenceRomDegrees;
  final double referenceTempoSeconds;

  /// Per-repetition measurements against the reference. Null only for results
  /// restored from a raw engine document.
  final MovementComparison? comparison;

  /// The written feedback for this recording, with its evidence.
  final SessionReport? report;

  bool get needsSetupHelp =>
      sessionConfidence == 'insufficient' || repCount == null || repCount == 0;
}

class MotionRepObservation {
  const MotionRepObservation({
    required this.index,
    required this.side,
    required this.startSeconds,
    required this.peakSeconds,
    required this.endSeconds,
    required this.romDegrees,
    required this.romPercentOfReference,
    required this.tempoSeconds,
    required this.leftRomDegrees,
    required this.rightRomDegrees,
    required this.sideRangeRatio,
    required this.confidence,
    required this.reasonCodes,
  });

  factory MotionRepObservation.fromComparison(
    RepetitionComparison rep,
    ConfidenceLevel confidence,
  ) => MotionRepObservation(
    index: rep.index,
    side: rep.side,
    startSeconds: rep.startMs / 1000,
    peakSeconds: rep.peakMs / 1000,
    endSeconds: rep.endMs / 1000,
    romDegrees: rep.romDeg,
    romPercentOfReference: 100 * rep.rangeRatio,
    tempoSeconds: rep.durationS,
    leftRomDegrees: rep.leftDeg,
    rightRomDegrees: rep.rightDeg,
    sideRangeRatio: rep.sideRatio,
    confidence: confidence.name,
    reasonCodes: const <String>[],
  );

  factory MotionRepObservation.fromDocument(Map<String, Object?> document) =>
      MotionRepObservation(
        index: (document['index']! as num).toInt(),
        side: document['side'] as String? ?? 'both',
        startSeconds: (document['start_s']! as num).toDouble(),
        peakSeconds: (document['peak_s']! as num).toDouble(),
        endSeconds: (document['end_s']! as num).toDouble(),
        romDegrees: (document['rom_deg']! as num).toDouble(),
        romPercentOfReference: (document['rom_pct_of_reference']! as num)
            .toDouble(),
        tempoSeconds: (document['tempo_s']! as num).toDouble(),
        leftRomDegrees: (document['left_rom_deg'] as num?)?.toDouble(),
        rightRomDegrees: (document['right_rom_deg'] as num?)?.toDouble(),
        sideRangeRatio: (document['symmetry_lr_rom_ratio'] as num?)?.toDouble(),
        confidence: document['confidence']! as String,
        reasonCodes: List<String>.from(
          document['reason_codes']! as List<Object?>,
        ),
      );

  final int index;

  /// Which side performed the movement: 'left', 'right', or 'both'.
  final String side;
  final double startSeconds;
  final double peakSeconds;
  final double endSeconds;
  final double romDegrees;
  final double romPercentOfReference;
  final double tempoSeconds;
  final double? leftRomDegrees;
  final double? rightRomDegrees;
  final double? sideRangeRatio;
  final String confidence;
  final List<String> reasonCodes;
}
