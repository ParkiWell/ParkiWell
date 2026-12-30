/// Conditioning shared by every offline consumer of a pose stream.
///
/// The stage decides which frames can be trusted, turns them into filtered
/// joint angles, and summarizes how much of the session was visible. Frames
/// that cannot be trusted become gaps, never estimates.
library;

import 'dart:math' as math;

import 'confidence.dart';
import 'exercise_specs.dart';
import 'features.dart';
import 'filtering.dart';
import 'models.dart';

const double filterCutoffHz = 6;
const int filterOrder = 4;

/// Longest dropout that is bridged by interpolation. An arm or leg travels
/// only a few degrees in this time at exercise speed.
const int maximumBridgedGapMs = 300;

/// Time excluded on each side of a tracking jump.
const int discontinuityMarginMs = 100;

/// Jumps closer together than this enclose one misplaced stretch, such as a
/// skeleton that moves to a bystander and back. The whole stretch is excluded.
const int discontinuityPairMs = 1000;

/// Shortest unbroken view of the body that counts as the start or the end of
/// the exercise. Someone who films alone walks to and from the phone, and the
/// model finds single poses on the way.
const int stableViewMs = 500;

/// Share of the template's minimum rate that is still accepted. A 15 fps
/// camera with whole-millisecond timestamps measures 14.9 Hz.
const double samplingRateTolerance = 0.9;

final class SessionSignals {
  const SessionSignals({
    required this.frames,
    required this.timestampsMs,
    required this.durationS,
    required this.coverage,
    required this.samplingHz,
    required this.cutoffHz,
    required this.maximumInterpolatedGapFrames,
    required this.discontinuities,
    required this.features,
  });

  /// Input frames, with untrusted ones replaced by frames without landmarks.
  final List<PoseFrame> frames;
  final List<int> timestampsMs;

  /// Seconds between the first and the last stable view of the body.
  final double durationS;

  /// Visibility between those two moments. The time before and after them
  /// belongs to no exercise.
  final CoverageAssessment coverage;
  final double samplingHz;
  final double cutoffHz;
  final int maximumInterpolatedGapFrames;

  /// Number of tracking jumps whose surroundings were excluded.
  final int discontinuities;

  /// Filtered series for every feature of the exercise.
  final Map<String, List<double>> features;
}

SessionSignals conditionSession(
  PoseStream stream,
  ExerciseTemplate template,
  ExerciseSpec spec,
) {
  final ConfidencePolicy policy = template.confidencePolicy;
  final List<int> required = <int>[
    for (final String name in template.requiredLandmarks)
      landmarkIndex[name] ??
          (throw UnsupportedError('unsupported required landmark: $name')),
  ];
  final List<int> timestampsMs = <int>[
    for (final PoseFrame frame in stream.frames) frame.timestampMs,
  ];
  final double samplingHz = estimateSamplingHz(timestampsMs);

  // Hide the frames that cannot support a measurement.
  final List<int> jumps =
      assessPoseDiscontinuities(stream, required).frameIndices;
  final List<(int, int)> excluded = _excludedIntervals(
    <int>[for (final int jump in jumps) timestampsMs[jump]],
  );
  final List<PoseFrame> frames = <PoseFrame>[
    for (final PoseFrame frame in stream.frames)
      _isTrusted(frame, required, policy.visibilityThreshold) &&
              !excluded.any(
                ((int, int) interval) =>
                    frame.timestampMs >= interval.$1 &&
                    frame.timestampMs <= interval.$2,
              )
          ? frame
          : PoseFrame(timestampMs: frame.timestampMs, landmarks: null),
  ];
  PoseStream streamOf(List<PoseFrame> frames) => PoseStream(
        schemaVersion: stream.schemaVersion,
        engineVersion: stream.engineVersion,
        poseModel: stream.poseModel,
        camera: stream.camera,
        frames: frames,
      );
  final PoseStream trusted = streamOf(frames);
  final (int start, int end) = _practiceSpan(frames);

  CoverageAssessment coverage = assessTrackingCoverage(
    streamOf(frames.sublist(start, end)),
    required,
    visibilityThreshold: policy.visibilityThreshold,
    minimumCoverage: policy.minimumSessionCoverage,
  );
  if (jumps.isNotEmpty) {
    coverage = coverage.copyWith(
      level: coverage.level == ConfidenceLevel.high
          ? ConfidenceLevel.partial
          : coverage.level,
      reasons: <ReasonCode>[...coverage.reasons, ReasonCode.poseDiscontinuity],
    );
  }
  if (coverage.totalFrames > 0 &&
      samplingHz < samplingRateTolerance * policy.minimumSamplingHz) {
    coverage = coverage.copyWith(
      level: ConfidenceLevel.insufficient,
      reasons: <ReasonCode>[...coverage.reasons, ReasonCode.lowSamplingRate],
    );
  }

  final double cutoffHz =
      samplingHz > 0 ? math.min(filterCutoffHz, 0.4 * samplingHz) : 0.1;
  final int bridgedFrames = math.max(
    policy.maximumInterpolatedGapFrames,
    (maximumBridgedGapMs * samplingHz / 1000).floor(),
  );
  final Map<String, List<double>> raw = computeFeatures(trusted, spec);
  return SessionSignals(
    frames: frames,
    timestampsMs: timestampsMs,
    durationS: end - start < 2
        ? 0
        : (timestampsMs[end - 1] - timestampsMs[start]) / 1000,
    coverage: coverage,
    samplingHz: samplingHz,
    cutoffHz: cutoffHz,
    maximumInterpolatedGapFrames: bridgedFrames,
    discontinuities: jumps.length,
    features: timestampsMs.length < 2
        ? raw
        : raw.map(
            (String name, List<double> values) =>
                MapEntry<String, List<double>>(
              name,
              lowpassTimestamped(
                values,
                timestampsMs,
                cutoffHz: cutoffHz,
                order: filterOrder,
                maxGapFrames: bridgedFrames,
              ),
            ),
          ),
  );
}

/// The frames from the start of the first stable view of the body to the end
/// of the last one, or all of [frames] when there is none.
(int, int) _practiceSpan(List<PoseFrame> frames) {
  int? first;
  int end = frames.length;
  int run = 0;
  for (int index = 0; index < frames.length; index += 1) {
    if (frames[index].landmarks == null) {
      run = index + 1;
      continue;
    }
    if (frames[index].timestampMs - frames[run].timestampMs >= stableViewMs) {
      first ??= run;
      end = index + 1;
    }
  }
  return first == null ? (0, frames.length) : (first, end);
}

List<(int, int)> _excludedIntervals(List<int> jumpTimesMs) {
  final List<(int, int)> intervals = <(int, int)>[];
  for (final int time in jumpTimesMs) {
    final int start = time - discontinuityMarginMs;
    final int end = time + discontinuityMarginMs;
    if (intervals.isNotEmpty &&
        time - (intervals.last.$2 - discontinuityMarginMs) <=
            discontinuityPairMs) {
      intervals.last = (intervals.last.$1, end);
    } else {
      intervals.add((start, end));
    }
  }
  return intervals;
}

bool _isTrusted(PoseFrame frame, List<int> required, double threshold) {
  final List<PoseLandmark>? points = frame.landmarks;
  return points != null &&
      required.every(
        (int index) =>
            points[index].position?.isFinite == true &&
            points[index].visibility.isFinite &&
            points[index].visibility >= threshold,
      );
}
