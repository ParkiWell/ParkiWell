/// Banded dynamic time warping between one repetition and the reference.
library;

import 'dart:math' as math;

/// Steps each repetition is resampled to before alignment.
const int alignmentSteps = 40;

/// Largest shift between matched steps, as a share of the repetition.
const double alignmentBand = 0.25;

final class Alignment {
  const Alignment({required this.distance, required this.matches});

  /// Mean absolute difference per matched step and feature, in degrees.
  final double distance;

  /// Matched step pairs, first the observed step and then the reference step.
  final List<(int, int)> matches;
}

/// Align two multi-feature series of [alignmentSteps] samples each.
Alignment alignSeries(List<List<double>> observed, List<List<double>> target) {
  final int size = observed.first.length;
  final int band = math.max(1, (alignmentBand * size).round());
  final List<List<double>> cost = List<List<double>>.generate(
    size,
    (_) => List<double>.filled(size, double.infinity),
  );
  double difference(int row, int column) {
    double total = 0;
    for (int feature = 0; feature < observed.length; feature += 1) {
      total += (observed[feature][row] - target[feature][column]).abs();
    }
    return total / observed.length;
  }

  double at(int row, int column) =>
      row < 0 || column < 0 ? double.infinity : cost[row][column];
  for (int row = 0; row < size; row += 1) {
    for (int column = math.max(0, row - band);
        column <= math.min(size - 1, row + band);
        column += 1) {
      final double previous = row == 0 && column == 0
          ? 0
          : math.min(
              at(row - 1, column - 1),
              math.min(at(row - 1, column), at(row, column - 1)),
            );
      cost[row][column] = previous + difference(row, column);
    }
  }

  // Walk back along the cheapest path.
  final List<(int, int)> matches = <(int, int)>[(size - 1, size - 1)];
  int row = size - 1;
  int column = size - 1;
  while (row > 0 || column > 0) {
    final double diagonal = at(row - 1, column - 1);
    final double up = at(row - 1, column);
    final double left = at(row, column - 1);
    if (diagonal <= up && diagonal <= left) {
      row -= 1;
      column -= 1;
    } else if (up <= left) {
      row -= 1;
    } else {
      column -= 1;
    }
    matches.add((row, column));
  }
  return Alignment(
    distance: cost[size - 1][size - 1] / matches.length,
    matches: matches.reversed.toList(growable: false),
  );
}

/// Resample a finite series to [alignmentSteps] evenly spaced samples.
List<double>? resampleSteps(List<double> values) {
  if (values.length < 2 || values.any((double value) => !value.isFinite)) {
    return null;
  }
  return List<double>.generate(alignmentSteps, (int step) {
    final double position = step * (values.length - 1) / (alignmentSteps - 1);
    final int index = math.min(position.floor(), values.length - 2);
    return values[index] +
        (values[index + 1] - values[index]) * (position - index);
  });
}
