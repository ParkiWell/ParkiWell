import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/feature_flags.dart';

/// Stored with every result. The account compares a summary only with results of
/// the same version, so a change to a score needs a new one.
const String motionCoachEngineVersion = '0.6.0';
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

class MotionCoachAnalyzer {
  const MotionCoachAnalyzer();

  /// [template] is the exercise's raw `exercise-template.v1` document, as
  /// loaded by `MotionReferenceLibrary.templateFor`. Passing the JSON keeps
  /// the request isolate-sendable. [usualRomDeg] is the range that the
  /// person usually reaches, for [buildSessionReport]. See
  /// [compareToReference] for [breaks].
  Future<MotionAnalysisResult> analyze({
    required List<PoseFrame> frames,
    required Map<String, Object?> template,
    double? usualRomDeg,
    List<RecordingBreak> breaks = const <RecordingBreak>[],
  }) => Isolate.run(
    () => analyzeMotion(
      frames: frames,
      template: template,
      usualRomDeg: usualRomDeg,
      breaks: breaks,
    ),
  );
}

/// Compare [frames] with the reference in [template] on the current isolate.
MotionAnalysisResult analyzeMotion({
  required List<PoseFrame> frames,
  required Map<String, Object?> template,
  double? usualRomDeg,
  List<RecordingBreak> breaks = const <RecordingBreak>[],
}) => MotionAnalysisResult.fromComparison(
  compareToReference(frames: frames, template: template, breaks: breaks),
  usualRomDeg: usualRomDeg,
);

class MotionAnalysisResult {
  const MotionAnalysisResult({
    required this.sessionConfidence,
    required this.reasonCodes,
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
  /// not look like the exercise.
  factory MotionAnalysisResult.fromComparison(
    MovementComparison comparison, {
    double? usualRomDeg,
  }) {
    final bool insufficient =
        comparison.confidence == ConfidenceLevel.insufficient;
    final double? range = comparison.rangeRatio;
    return MotionAnalysisResult(
      sessionConfidence: comparison.confidence.name,
      reasonCodes: <String>[
        for (final ReasonCode reason in comparison.reasons) reason.serialized,
        if (comparison.match == ExerciseMatch.different)
          DiscardReason.differentMovement.code,
      ],
      coverage: comparison.coverage,
      repCount: insufficient ? null : comparison.countedRepetitions,
      rangeDegrees: range == null ? null : range * comparison.reference.romDeg,
      rangePercentOfReference: range == null ? null : 100 * range,
      comparison: comparison,
      report: buildSessionReport(comparison, usualRomDeg: usualRomDeg),
    );
  }

  final String sessionConfidence;
  final List<String> reasonCodes;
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
