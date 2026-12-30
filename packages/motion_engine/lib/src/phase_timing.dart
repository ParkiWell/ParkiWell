/// Timing and steadiness of one out-and-back movement.
library;

import 'dart:math' as math;

import 'filtering.dart';

/// Rate at which movements are resampled before their shape is measured.
const double shapeSamplingHz = 30;

/// Cutoff for the steadiness measure. Quicker shaking is filtered out on
/// purpose. The engine must not measure tremor, and landmark jitter occupies
/// the same band.
const double steadinessCutoffHz = 3;

/// Progress slower than this share of the phase's own average counts as a
/// hesitation. Moving backward counts as well.
const double hesitationSpeedRatio = 0.2;

final class PhaseTiming {
  const PhaseTiming({
    required this.outS,
    required this.holdS,
    required this.backS,
  });

  /// Seconds from leaving rest to within a tenth of the top.
  final double outS;

  /// Seconds spent within a tenth of the top.
  final double holdS;

  /// Seconds from leaving the top to resting again.
  final double backS;
}

/// Measure the phases of one repetition, or null when it has no shape.
PhaseTiming? measurePhases(List<double> values, List<num> timestampsMs) {
  final _Movement? movement = _Movement.from(values, timestampsMs);
  return movement == null
      ? null
      : PhaseTiming(
          outS: (movement.topStart - movement.outStart) / shapeSamplingHz,
          holdS: (movement.topEnd - movement.topStart) / shapeSamplingHz,
          backS: (movement.backEnd - movement.topEnd) / shapeSamplingHz,
        );
}

/// Share of the moving time spent stalled or going backward, from 0 to 1.
///
/// Reference footage and analytic bodies measure 0 to 0.15. Stepwise or
/// strongly interrupted movement measures 0.25 or more.
double? measureHesitation(List<double> values, List<num> timestampsMs) {
  final _Movement? movement = _Movement.from(values, timestampsMs);
  if (movement == null) {
    return null;
  }
  final List<double> samples = movement.values;
  int stalled = 0;
  int total = 0;
  void phase(int from, int to, int direction) {
    if (to - from < 2) {
      return;
    }
    final double average =
        direction * (samples[to] - samples[from]) / (to - from);
    for (int index = from + 1; index <= to; index += 1) {
      total += 1;
      if (direction * (samples[index] - samples[index - 1]) <
          hesitationSpeedRatio * average) {
        stalled += 1;
      }
    }
  }

  phase(movement.outStart, movement.topStart, 1);
  phase(movement.topEnd, movement.backEnd, -1);
  final double moving = total == 0 ? 0 : stalled / total;

  // A large wobble near the top stays inside the hold, where the phase loops
  // do not look. Its travel relative to the range reveals it.
  double travel = 0;
  for (int index = movement.topStart + 1;
      index <= movement.topEnd;
      index += 1) {
    travel += (samples[index] - samples[index - 1]).abs();
  }
  final double wobble = 0.5 * (travel / movement.range - 0.2);
  return math.max(moving, wobble).clamp(0.0, 1.0);
}

/// A repetition resampled at a fixed rate with its phase limits located.
final class _Movement {
  const _Movement({
    required this.values,
    required this.range,
    required this.outStart,
    required this.topStart,
    required this.topEnd,
    required this.backEnd,
  });

  static _Movement? from(List<double> values, List<num> timestampsMs) {
    final List<double> uniform = resampleUniform(
      values,
      timestampsMs,
      shapeSamplingHz,
    );
    if (uniform.length < 6) {
      return null;
    }
    final List<double> smooth = lowpassSegmented(
      uniform,
      shapeSamplingHz,
      cutoffHz: steadinessCutoffHz,
    );
    int top = 0;
    for (int index = 1; index < smooth.length; index += 1) {
      if (smooth[index] > smooth[top]) {
        top = index;
      }
    }
    final double low = smooth.reduce(math.min);
    final double range = smooth[top] - low;
    if (!range.isFinite || range <= 0) {
      return null;
    }
    bool resting(double value) => value <= low + 0.15 * range;
    bool atTop(double value) => value >= low + 0.9 * range;
    final int topStart = smooth.indexWhere(atTop);
    final int topEnd = smooth.lastIndexWhere(atTop);
    int outStart = topStart;
    while (outStart > 0 && !resting(smooth[outStart])) {
      outStart -= 1;
    }
    int backEnd = topEnd;
    while (backEnd < smooth.length - 1 && !resting(smooth[backEnd])) {
      backEnd += 1;
    }
    return _Movement(
      values: smooth,
      range: range,
      outStart: outStart,
      topStart: topStart,
      topEnd: topEnd,
      backEnd: backEnd,
    );
  }

  final List<double> values;
  final double range;
  final int outStart;
  final int topStart;
  final int topEnd;
  final int backEnd;
}

/// Linearly resample a series, skipping samples that are not finite.
List<double> resampleUniform(
  List<double> values,
  List<num> timestampsMs,
  double samplingHz,
) {
  final List<double> times = <double>[];
  final List<double> finite = <double>[];
  for (int index = 0; index < values.length; index += 1) {
    if (values[index].isFinite) {
      times.add(timestampsMs[index].toDouble());
      finite.add(values[index]);
    }
  }
  if (finite.length < 2) {
    return finite;
  }
  final int count = ((times.last - times.first) * samplingHz / 1000).floor();
  final List<double> output = <double>[];
  int left = 0;
  for (int index = 0; index <= count; index += 1) {
    final double time = times.first + 1000 * index / samplingHz;
    while (left < times.length - 2 && times[left + 1] < time) {
      left += 1;
    }
    final double fraction =
        ((time - times[left]) / (times[left + 1] - times[left]))
            .clamp(0.0, 1.0);
    output.add(finite[left] + (finite[left + 1] - finite[left]) * fraction);
  }
  return output;
}
