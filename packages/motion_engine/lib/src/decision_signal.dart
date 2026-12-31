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
  /// [leastDeg] is the smallest movement that means something. Tremor moves
  /// all parts of the time alike. A slow movement separates the first part
  /// from the last, and a turn separates the middle from both ends.
  double? stillLevel(int forMs, double leastDeg) {
    final int now = _lastMs!;
    final int from = now - forMs;
    if (_recent.isEmpty || _recent.first.$1 > from + 100) return null;
    final List<double> sums = <double>[0, 0, 0];
    final List<int> counts = <int>[0, 0, 0];
    double low = double.infinity;
    double high = double.negativeInfinity;
    for (final (int ms, double angle) in _recent.reversed) {
      if (ms < from) break;
      final int part = math.min(2, 3 * (ms - from) ~/ forMs);
      sums[part] += angle;
      counts[part] += 1;
      low = math.min(low, angle);
      high = math.max(high, angle);
    }
    if (counts.contains(0) || high - low > 0.7 * leastDeg) return null;
    final List<double> means = <double>[
      for (int part = 0; part < 3; part += 1) sums[part] / counts[part],
    ];
    return means.reduce(math.max) - means.reduce(math.min) > 0.12 * leastDeg
        ? null
        : (sums[0] + sums[1] + sums[2]) / (counts[0] + counts[1] + counts[2]);
  }

  /// The mean and the range of the calmest stretch of [forMs], or null when
  /// there was not enough to see.
  (double, double)? calmest(int forMs) {
    (double, double)? best;
    for (int first = 0; first < _recent.length; first += 1) {
      final int until = _recent[first].$1 + forMs;
      if (until > _recent.last.$1) break;
      final List<double> angles = <double>[
        for (final (int ms, double angle) in _recent.skip(first))
          if (ms <= until) angle,
      ];
      if (angles.length < forMs / 200) continue;
      final double range = angles.reduce(math.max) - angles.reduce(math.min);
      if (best == null || range < best.$2) {
        final double sum = angles.reduce((double a, double b) => a + b);
        best = (sum / angles.length, range);
      }
    }
    return best;
  }
}
