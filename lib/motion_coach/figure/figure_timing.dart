/// The pace of a demonstration.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../widgets/slow_ticker.dart';

/// One moment of a demonstration.
@immutable
class FigureMoment {
  const FigureMoment(
    this.amount, {
    this.otherSide = false,
    this.isReturning = false,
    this.arrow = 0,
  });

  /// The moment at [position] in a demonstration that goes on without end. One
  /// repetition holds the start for a second, moves for two, holds the peak for
  /// one, and returns for two.
  factory FigureMoment.at(Duration position, {required bool alternates}) {
    final int repetitions =
        position.inMicroseconds ~/ repetition.inMicroseconds;
    final double second =
        (position.inMicroseconds % repetition.inMicroseconds) / 1e6;
    return FigureMoment(
      switch (second) {
        < 1 => 0,
        < 3 => ease((second - 1) / 2),
        < 4 => 1,
        _ => ease((6 - second) / 2),
      },
      otherSide: alternates && repetitions.isOdd,
      isReturning: second >= 4,
      // The arrow fades before the way back begins.
      arrow: second < 3.6
          ? 1
          : second < 4
          ? (4 - second) / 0.4
          : 0,
    );
  }

  static const Duration repetition = Duration(seconds: 6);

  /// The starting position, with the arrow that says where to go.
  static const FigureMoment start = FigureMoment(0, arrow: 1);

  /// How far the movement is, from 0 at the start to 1 at the peak.
  final double amount;

  /// Whether the left side does the work, in an exercise that changes sides.
  final bool otherSide;
  final bool isReturning;

  /// How clearly the arrow shows, from 0 to 1.
  final double arrow;

  /// Begins and ends slowly. [t] runs from 0 to 1.
  static double ease(double t) => (1 - math.cos(math.pi * t)) / 2;

  // The figure is painted again only when its moment is another one, so it
  // costs nothing while it holds a position.
  @override
  bool operator ==(Object other) =>
      other is FigureMoment &&
      other.amount == amount &&
      other.otherSide == otherSide &&
      other.isReturning == isReturning &&
      other.arrow == arrow;

  @override
  int get hashCode => Object.hash(amount, otherSide, isReturning, arrow);
}

/// Moves a figure through one repetition after another.
class FigureClock {
  FigureClock({required this.alternates, this.onEnd});

  final bool alternates;

  /// Called once the movement was shown, to both sides if it has two. With this
  /// set the clock stops there, and without it the clock goes on.
  VoidCallback? onEnd;

  /// Runs at half speed.
  bool isSlow = false;

  final ValueNotifier<FigureMoment> moment = ValueNotifier<FigureMoment>(
    FigureMoment.start,
  );

  /// Time shown so far, without pauses.
  Duration get position => _position;
  Duration _position = Duration.zero;
  Duration _elapsed = Duration.zero;

  late final SlowTicker _ticker = SlowTicker((Duration elapsed) {
    final Duration step = elapsed - _elapsed;
    _elapsed = elapsed;
    _position += isSlow ? step ~/ 2 : step;
    final VoidCallback? end = onEnd;
    if (end != null &&
        _position >= FigureMoment.repetition * (alternates ? 2 : 1)) {
      run(false);
      rewind();
      end();
      return;
    }
    moment.value = FigureMoment.at(_position, alternates: alternates);
  });

  bool get isRunning => _ticker.isRunning;

  void run(bool shouldRun) => _ticker.run(shouldRun);

  /// Goes back to the starting position.
  void rewind() {
    _position = Duration.zero;
    moment.value = FigureMoment.start;
  }

  void dispose() {
    _ticker.dispose();
    moment.dispose();
  }
}
