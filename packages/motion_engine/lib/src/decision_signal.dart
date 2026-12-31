import 'dart:math' as math;

/// The smoothed angle that decides about repetitions, with its recent past.
final class DecisionSignal {
  /// Tremor starts at 3 Hz, and a deliberate repetition takes about a second or
  /// longer. The cutoff lies between the two.
  static const double _cutoffHz = 1.5;

  /// After a longer gap, the smoothing starts again from the new angle.
  static const int _maximumGapMs = 300;

  /// Long enough to look back to the start of a slow movement.
  static const int _keptMs = 8000;

  final List<(int, double)> _recent = <(int, double)>[];
  double _first = 0;
  double _second = 0;
  int? _lastMs;

  /// Time of the latest angle, or null before the first one.
  int? get lastMs => _lastMs;

  /// The smoothed angle now, in degrees.
  double get value => _second;

  /// The angle with less smoothing and half of the delay, for display.
  double get quickValue => _first;

  /// Smoothed angles with their times, oldest first.
  List<(int, double)> get recent => _recent;

  void add(double angle, int ms) {
    final int? last = _lastMs;
    if (last == null || ms - last > _maximumGapMs) {
      _first = _second = angle;
    } else {
      final double weight =
          1 - math.exp(-2 * math.pi * _cutoffHz * (ms - last) / 1000);
      _first += weight * (angle - _first);
      _second += weight * (_first - _second);
    }
    _lastMs = ms;
    _recent.add((ms, _second));
  }

  /// Drop the past that no movement needs any more.
  void trim() {
    final int now = _lastMs!;
    int old = 0;
    while (now - _recent[old].$1 > _keptMs) {
      old += 1;
    }
    _recent.removeRange(0, old);
  }

  void clear() {
    _recent.clear();
    _lastMs = null;
  }

  /// The mean angle of the last [forMs] when the limb was still, or null.
  ///
  /// [leastDeg] is the smallest movement that means something.
  double? stillLevel(int forMs, double leastDeg) {
    final _Stretch? stretch = _stretchBefore(_recent.length, forMs);
    return stretch != null && stretch.isStill(leastDeg)
        ? stretch.meanDeg
        : null;
  }

  /// The calmest stretch of [forMs]: its mean when the limb was still, and its
  /// range. Null when there was not enough to see.
  ({double? levelDeg, double rangeDeg})? calmest(int forMs, double leastDeg) {
    _Stretch? calmest;
    for (int end = 1; end <= _recent.length; end += 1) {
      final _Stretch? stretch = _stretchBefore(end, forMs);
      if (stretch != null &&
          stretch.rangeDeg < (calmest?.rangeDeg ?? double.infinity)) {
        calmest = stretch;
      }
    }
    return calmest == null
        ? null
        : (
            levelDeg: calmest.isStill(leastDeg) ? calmest.meanDeg : null,
            rangeDeg: calmest.rangeDeg,
          );
  }

  /// The [forMs] that end before the sample [end], or null when they are not
  /// covered.
  _Stretch? _stretchBefore(int end, int forMs) {
    if (end == 0) return null;
    final int from = _recent[end - 1].$1 - forMs;
    if (_recent.first.$1 > from + 100) return null;
    final List<double> sums = <double>[0, 0, 0];
    final List<int> counts = <int>[0, 0, 0];
    double low = double.infinity;
    double high = double.negativeInfinity;
    for (int index = end - 1; index >= 0; index -= 1) {
      final (int ms, double angle) = _recent[index];
      if (ms < from) break;
      final int part = math.min(2, 3 * (ms - from) ~/ forMs);
      sums[part] += angle;
      counts[part] += 1;
      low = math.min(low, angle);
      high = math.max(high, angle);
    }
    return counts.contains(0)
        ? null
        : _Stretch(
            meanDeg: (sums[0] + sums[1] + sums[2]) /
                (counts[0] + counts[1] + counts[2]),
            rangeDeg: high - low,
            partsDeg: <double>[
              for (int part = 0; part < 3; part += 1) sums[part] / counts[part],
            ],
          );
  }
}

/// A piece of the signal, and the means of its three parts.
final class _Stretch {
  const _Stretch({
    required this.meanDeg,
    required this.rangeDeg,
    required this.partsDeg,
  });

  final double meanDeg;
  final double rangeDeg;
  final List<double> partsDeg;

  /// Tremor moves all three parts alike. A slow movement separates the first
  /// part from the last, and a turn separates the middle from both ends.
  bool isStill(double leastDeg) =>
      rangeDeg <= 0.7 * leastDeg &&
      partsDeg.reduce(math.max) - partsDeg.reduce(math.min) <= 0.12 * leastDeg;
}
