import 'filtering.dart';
import 'motion_sample.dart';

/// Shortest unbroken view of the body that counts as the start or the end of
/// the exercise. Someone who films alone walks to and from the phone, and the
/// model finds single poses on the way.
const int stableViewMs = 500;

/// Lowest frame rate at which the counter finds slow and quick repetitions
/// alike.
const double minimumSamplingHz = 8;

/// How much of a recording the camera could see.
final class TrackingQuality {
  const TrackingQuality({
    required this.coverage,
    required this.samplingHz,
    required this.durationS,
    required this.jumps,
  });

  factory TrackingQuality.of(List<MotionSample> samples) {
    final (int start, int end) = _practiceSpan(samples);
    final List<MotionSample> practice = samples.sublist(start, end);
    int jumps = 0;
    for (int index = 1; index < samples.length; index += 1) {
      if (samples[index].isJump && !samples[index - 1].isJump) jumps += 1;
    }
    return TrackingQuality(
      coverage: practice.isEmpty
          ? 0
          : practice.where((MotionSample sample) => sample.isClear).length /
              practice.length,
      samplingHz: estimateSamplingHz(<int>[
        for (final MotionSample sample in samples) sample.frame.timestampMs,
      ]),
      durationS: practice.length < 2
          ? 0
          : (practice.last.frame.timestampMs -
                  practice.first.frame.timestampMs) /
              1000,
      jumps: jumps,
    );
  }

  /// Share of frames with every needed part in view, between the first and the
  /// last stable view of the body.
  final double coverage;
  final double samplingHz;

  /// Seconds between those two moments.
  final double durationS;

  /// Number of times that the pose jumped farther than a person can move.
  final int jumps;
}

/// The samples from the start of the first stable view of the body to the end
/// of the last one, or all of them when there is none.
(int, int) _practiceSpan(List<MotionSample> samples) {
  int? first;
  int end = samples.length;
  int run = 0;
  for (int index = 0; index < samples.length; index += 1) {
    if (!samples[index].isClear) {
      run = index + 1;
      continue;
    }
    final int seenMs =
        samples[index].frame.timestampMs - samples[run].frame.timestampMs;
    if (seenMs >= stableViewMs) {
      first ??= run;
      end = index + 1;
    }
  }
  return first == null ? (0, samples.length) : (first, end);
}
