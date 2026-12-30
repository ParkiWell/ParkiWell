import 'confidence.dart';
import 'filtering.dart';

final class RepBoundary {
  const RepBoundary({
    required this.startIndex,
    required this.peakIndex,
    required this.endIndex,
    required this.startTimestampMs,
    required this.peakTimestampMs,
    required this.endTimestampMs,
    required this.amplitudeDeg,
    required this.durationS,
    this.confidence = ConfidenceLevel.high,
    this.reasonCodes = const <ReasonCode>[],
  });

  final int startIndex;
  final int peakIndex;
  final int endIndex;
  final double startTimestampMs;
  final double peakTimestampMs;
  final double endTimestampMs;
  final double amplitudeDeg;
  final double durationS;
  final ConfidenceLevel confidence;
  final List<ReasonCode> reasonCodes;
}

/// Why a movement that began was left out of the accepted repetitions.
enum DiscardReason {
  /// Tracking was lost while the movement was in progress.
  trackingGap('tracking_gap'),

  /// The recording started or stopped during the movement.
  recordingEdge('recording_edge'),
  tooSmall('too_small'),
  tooQuick('too_quick'),
  tooSlow('too_slow'),

  /// Only one side moved in an exercise that uses both sides together.
  oneSideOnly('one_side_only'),

  /// The movement did not look like the coached exercise.
  differentMovement('different_movement');

  const DiscardReason(this.code);

  final String code;
}

final class DiscardedMovement {
  const DiscardedMovement({
    required this.startTimestampMs,
    required this.endTimestampMs,
    required this.reason,
    required this.amplitudeDeg,
  });

  final double startTimestampMs;
  final double endTimestampMs;
  final DiscardReason reason;

  /// Range seen before the movement was discarded. After a tracking gap this
  /// covers only the visible part.
  final double amplitudeDeg;
}

/// Accepted repetitions together with the movements that were left out.
final class Segmentation {
  const Segmentation({required this.repetitions, required this.discarded});

  final List<RepBoundary> repetitions;
  final List<DiscardedMovement> discarded;
}

final class SegmentationConfig {
  SegmentationConfig({
    required this.referenceRomDeg,
    required this.referenceTempoS,
    this.minimumRomRatio = 0.25,
    this.activationRatio = 0.15,
    this.reversalRatio = 0.08,
    this.returnRatio = 0.20,
    this.minimumDurationRatio = 0.35,
    this.maximumDurationRatio = 6,
  }) {
    if (!referenceRomDeg.isFinite || referenceRomDeg <= 0) {
      throw ArgumentError.value(referenceRomDeg, 'referenceRomDeg');
    }
    if (!referenceTempoS.isFinite || referenceTempoS <= 0) {
      throw ArgumentError.value(referenceTempoS, 'referenceTempoS');
    }
  }

  final double referenceRomDeg;
  final double referenceTempoS;
  final double minimumRomRatio;
  final double activationRatio;
  final double reversalRatio;
  final double returnRatio;
  final double minimumDurationRatio;
  final double maximumDurationRatio;
}

/// Accepted repetitions only. See [segmentMovements] for the discarded ones.
List<RepBoundary> segmentReps(
  List<double> signal,
  List<num> timestampsMs,
  SegmentationConfig config,
) =>
    segmentMovements(signal, timestampsMs, config).repetitions;

/// Split [signal] into complete out-and-back repetitions.
///
/// Non-finite samples mark lost tracking. A repetition must be visible from
/// its resting position to its return, so a movement that touches a gap is
/// reported as discarded. Measuring the visible half would record a small
/// repetition that never happened.
Segmentation segmentMovements(
  List<double> signal,
  List<num> timestampsMs,
  SegmentationConfig config,
) {
  if (signal.length != timestampsMs.length) {
    throw ArgumentError('signal and timestampsMs must have equal length');
  }
  for (final num timestamp in timestampsMs) {
    // NaN defeats ordering comparisons below (every comparison is false),
    // so finiteness must be validated explicitly, as the Python engine does.
    if (!timestamp.toDouble().isFinite) {
      throw ArgumentError('timestampsMs must contain only finite values');
    }
  }
  for (int index = 1; index < timestampsMs.length; index += 1) {
    if (timestampsMs[index].toDouble() <= timestampsMs[index - 1].toDouble()) {
      throw ArgumentError('timestampsMs must be strictly increasing');
    }
  }
  final List<double> finite = <double>[
    for (final double value in signal)
      if (value.isFinite) value,
  ];
  if (finite.isEmpty) {
    return const Segmentation(
      repetitions: <RepBoundary>[],
      discarded: <DiscardedMovement>[],
    );
  }
  final _RunSegmenter segmenter = _RunSegmenter(
    values: signal,
    timestamps: timestampsMs,
    config: config,
    restLevel: percentile(finite, 10),
  );
  int index = 0;
  while (index < signal.length) {
    while (index < signal.length && !signal[index].isFinite) {
      index += 1;
    }
    final int start = index;
    while (index < signal.length && signal[index].isFinite) {
      index += 1;
    }
    segmenter.segment(start, index);
  }
  return Segmentation(
    repetitions: segmenter.repetitions,
    discarded: segmenter.discarded,
  );
}

/// Rest that has to be visible between a tracking gap and a movement before
/// the movement's full range can be trusted.
const double restBeforeMovementMs = 300;

/// Remaining share of the range at which a return counts as visible even if
/// tracking stops there. The range is known by then, and only the last moment
/// of the timing is missing.
const double nearlyReturnedShare = 0.3;

/// Smallest movement worth reporting as an attempt. Landmark noise reaches a
/// few degrees in exercises with a short range.
const double _minimumAttemptDeg = 5;

final class _RunSegmenter {
  _RunSegmenter({
    required this.values,
    required this.timestamps,
    required this.config,
    required this.restLevel,
  });

  final List<double> values;
  final List<num> timestamps;
  final SegmentationConfig config;

  /// Typical resting angle of the session, used to tell a run that begins at
  /// rest from one that begins partway through a movement.
  final double restLevel;
  final List<RepBoundary> repetitions = <RepBoundary>[];
  final List<DiscardedMovement> discarded = <DiscardedMovement>[];

  void segment(int runStart, int runEnd) {
    if (runEnd - runStart < 3) {
      return;
    }
    final double reference = config.referenceRomDeg;
    final double activation = config.activationRatio * reference;
    final double reversal = config.reversalRatio * reference;
    final double minimumRom = config.minimumRomRatio * reference;
    // A run that opens above the resting band has already missed the start of
    // its first movement. After a gap, a movement that begins almost at once
    // was probably under way before tracking returned.
    final bool opensAboveRest =
        values[runStart] > restLevel + config.returnRatio * reference;
    _SegmentState state = _SegmentState.seekingStart;
    int valley = runStart;
    int start = runStart;
    int peak = runStart;

    bool missedStart() =>
        valley - runStart <= 2 &&
        (opensAboveRest ||
            (runStart > 0 &&
                timestamps[start].toDouble() - timestamps[runStart].toDouble() <
                    restBeforeMovementMs));

    for (int index = runStart + 1; index < runEnd; index += 1) {
      final double value = values[index];
      if (state == _SegmentState.seekingStart) {
        if (value <= values[valley]) {
          valley = index;
        } else if (value - values[valley] >= activation) {
          // The boundary start is the activation-crossing sample, not the
          // valley index: on a flat rest plateau, sub-degree filter ripple
          // decides where the minimum lands, and a tempo measured from that
          // index would differ between implementations (and runs) by up to
          // the whole rest period. The valley VALUE stays authoritative for
          // amplitude.
          state = _SegmentState.raising;
          start = index;
          peak = index;
        }
        continue;
      }
      if (state == _SegmentState.raising) {
        if (value >= values[peak]) {
          peak = index;
          continue;
        }
        if (values[peak] - value < reversal) {
          continue;
        }
        final double attempt = values[peak] - values[valley];
        if (attempt < minimumRom) {
          if (attempt >= _minimumAttemptDeg) {
            _discard(start, index, valley, peak, DiscardReason.tooSmall);
          }
          state = _SegmentState.seekingStart;
          valley = index;
          continue;
        }
        state = _SegmentState.lowering;
        continue;
      }

      // Lowering: the repetition ends at the first sample back within the
      // return band, mirroring the activation-crossing start rule.
      final double observedRom = values[peak] - values[valley];
      final double returnLimit =
          values[valley] + config.returnRatio * observedRom;
      if (value > returnLimit) {
        continue;
      }
      if (missedStart()) {
        _discardAtEdge(start, index, valley, peak, atRecordingStart: true);
      } else {
        _accept(valley, start, peak, index, minimumRom);
      }
      state = _SegmentState.seekingStart;
      valley = index;
    }

    final double range = values[peak] - values[valley];
    if (state == _SegmentState.lowering &&
        values[runEnd - 1] - values[valley] <= nearlyReturnedShare * range &&
        !missedStart()) {
      _accept(valley, start, peak, runEnd - 1, minimumRom);
    } else if (state != _SegmentState.seekingStart &&
        values[peak] - values[valley] >= _minimumAttemptDeg) {
      _discardAtEdge(start, runEnd - 1, valley, peak, atRecordingStart: false);
    }
  }

  void _discardAtEdge(
    int start,
    int end,
    int valley,
    int peak, {
    required bool atRecordingStart,
  }) {
    final bool recordingEdge =
        atRecordingStart ? valley <= 2 : end == values.length - 1;
    // Both visible halves of one interrupted movement count once.
    if (atRecordingStart &&
        discarded.isNotEmpty &&
        discarded.last.reason == DiscardReason.trackingGap &&
        timestamps[start].toDouble() - discarded.last.endTimestampMs <
            1000 * config.referenceTempoS) {
      return;
    }
    _discard(
      start,
      end,
      valley,
      peak,
      recordingEdge ? DiscardReason.recordingEdge : DiscardReason.trackingGap,
    );
  }

  void _discard(
    int start,
    int end,
    int valley,
    int peak,
    DiscardReason reason,
  ) {
    discarded.add(
      DiscardedMovement(
        startTimestampMs: timestamps[start].toDouble(),
        endTimestampMs: timestamps[end].toDouble(),
        reason: reason,
        amplitudeDeg: values[peak] - values[valley],
      ),
    );
  }

  void _accept(int valley, int start, int peak, int end, double minimumRom) {
    final double amplitude = values[peak] -
        (values[valley] < values[end] ? values[valley] : values[end]);
    final double duration =
        (timestamps[end].toDouble() - timestamps[start].toDouble()) / 1000;
    final DiscardReason? rejection = amplitude < minimumRom
        ? DiscardReason.tooSmall
        : duration < config.minimumDurationRatio * config.referenceTempoS
            ? DiscardReason.tooQuick
            : duration > config.maximumDurationRatio * config.referenceTempoS
                ? DiscardReason.tooSlow
                : null;
    if (rejection != null) {
      _discard(start, end, valley, peak, rejection);
      return;
    }
    repetitions.add(
      RepBoundary(
        startIndex: start,
        peakIndex: peak,
        endIndex: end,
        startTimestampMs: timestamps[start].toDouble(),
        peakTimestampMs: timestamps[peak].toDouble(),
        endTimestampMs: timestamps[end].toDouble(),
        amplitudeDeg: amplitude,
        durationS: duration,
      ),
    );
  }
}

enum _SegmentState { seekingStart, raising, lowering }
