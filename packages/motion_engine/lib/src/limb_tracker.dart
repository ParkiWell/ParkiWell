import 'dart:math' as math;

import 'decision_signal.dart';
import 'detected_movement.dart';

/// Where a limb is on its way.
enum LimbPhase { rest, out, back }

/// Follows one limb, one pair of limbs, or one direction of the trunk, and
/// reports every movement away from rest and back.
///
/// All limits are degrees from the person's own resting position. The tracker
/// knows nothing about the pace or the range of the reference.
final class LimbTracker {
  LimbTracker(
    this.side, {
    required this.leastDeg,
    required this.restIsLowest,
  });

  /// `left`, `right`, or `both`.
  final String side;

  /// Smallest range that means something in this exercise.
  final double leastDeg;

  /// Whether no position of the exercise is lower than rest. In other
  /// exercises, the angle falls below rest when the person moves the opposite
  /// way.
  final bool restIsLowest;

  final DecisionSignal _signal = DecisionSignal();
  LimbPhase _phase = LimbPhase.rest;
  double _restDeg = double.nan;

  /// Whether the person has been still in the resting position.
  bool _knowsRest = false;

  /// Lowest angle since the last movement.
  double _lowDeg = double.infinity;

  /// Angle from which the current movement rose. It is above rest when the
  /// person had not come all the way back. The way back is measured from rest
  /// all the same. Measured from here, every half movement after the first one
  /// would count as a whole one.
  double _fromDeg = 0;

  /// Range that the current movement has to reach.
  double _minimumDeg = 0;
  int _beganMs = 0;
  double _peakDeg = 0;
  int _peakMs = 0;
  double _troughDeg = 0;
  int _troughMs = 0;
  int _hiddenMs = 0;
  int _endedMs = -1;

  LimbPhase get phase => _phase;
  bool get isMoving => _phase != LimbPhase.rest;

  /// Whether the resting position has been seen.
  bool get knowsRest => _restDeg.isFinite;
  double get restDeg => _restDeg;

  /// When the current movement began.
  int get beganMs => _beganMs;

  /// Distance from rest now, in degrees, for display.
  double get excursionDeg => knowsRest ? _signal.quickValue - _restDeg : 0;

  /// Whether the limb stays near the top of a movement that is large enough.
  bool get isAtTop {
    if (_phase != LimbPhase.out || _peakDeg - _fromDeg < _minimumDeg) {
      return false;
    }
    final int now = _signal.lastMs!;
    final double earlier = _signal.recent.reversed
        .firstWhere(
          ((int, double) sample) => now - sample.$1 >= _topMs,
          orElse: () => _signal.recent.first,
        )
        .$2;
    return (_signal.value - earlier).abs() <= 0.1 * (_peakDeg - _restDeg);
  }

  /// Start from a resting position that was measured before the exercise.
  void setRest(double restDeg) {
    _restDeg = _lowDeg = restDeg;
    _knowsRest = true;
  }

  /// Forget the current movement. The resting position is checked again.
  void interrupt() {
    _phase = LimbPhase.rest;
    _signal.clear();
    _knowsRest = false;
    _lowDeg = _restDeg;
  }

  /// Largest distance from rest between two moments.
  double farthestDeg(int fromMs, int toMs) => _signal.recent
      .where(((int, double) s) => s.$1 >= fromMs && s.$1 <= toMs)
      .fold(0, (double far, (int, double) s) => math.max(far, s.$2 - _restDeg));

  /// Add one angle, or NaN when the camera did not see enough. Returns the
  /// movement that this angle completed.
  ///
  /// [minimumDeg] is the range that counts for this person now.
  /// [mayRest] is false while another movement holds the limb away from rest.
  DetectedMovement? add(
    double angle,
    int ms, {
    required double minimumDeg,
    bool mayRest = true,
  }) {
    final int? last = _signal.lastMs;
    if (!angle.isFinite) {
      return isMoving && ms - last! > longestHiddenMs ? finish() : null;
    }
    final int gapMs = last == null ? 0 : ms - last;
    if (gapMs > 300) _hiddenMs += gapMs;
    if (gapMs > longestHiddenMs) {
      if (finish() case final DetectedMovement movement?) return movement;
      _knowsRest = false;
    }
    _signal.add(angle, ms);
    if (!knowsRest) _restDeg = _lowDeg = angle;
    switch (_phase) {
      case LimbPhase.rest:
        _minimumDeg = minimumDeg;
        if (mayRest) _followRest();
        _signal.trim();
        _watchForStart(ms);
        return null;
      case LimbPhase.out:
        return _goOut(ms);
      case LimbPhase.back:
        return _comeBack(ms);
    }
  }

  /// End a movement of which nothing more will be seen. It counts when the
  /// limb was nearly back, because its range is known by then.
  DetectedMovement? finish() {
    if (!isMoving) return null;
    final double rangeDeg = _peakDeg - _restDeg;
    final bool isNearlyBack =
        _phase == LimbPhase.back && _signal.value - _restDeg <= 0.45 * rangeDeg;
    final DetectedMovement movement = _end(
      isNearlyBack ? MovementOutcome.counted : MovementOutcome.lostFromView,
      _signal.lastMs!,
    );
    _knowsRest = false;
    return _peakDeg - _fromDeg >= _minimumDeg ? movement : null;
  }

  void _watchForStart(int ms) {
    final double angle = _signal.value;
    _lowDeg = math.min(_lowDeg, angle);
    _fromDeg = math.max(_restDeg, _lowDeg);
    if (angle - _fromDeg < 0.5 * _minimumDeg) return;
    _phase = LimbPhase.out;
    _beganMs = _peakMs = ms;
    _peakDeg = angle;
    _hiddenMs = 0;
  }

  DetectedMovement? _goOut(int ms) {
    final double angle = _signal.value;
    _raisePeak(ms);
    final double riseDeg = _peakDeg - _fromDeg;
    if (riseDeg < _minimumDeg) {
      if (angle - _fromDeg > 0.35 * _minimumDeg) return _endWhenEndless(ms);
      final DetectedMovement movement = _end(MovementOutcome.tooSmall, ms);
      // Anything smaller is as likely a change of posture as an attempt.
      return riseDeg >= 0.6 * _minimumDeg ? movement : null;
    }
    if (_peakDeg - angle < math.max(0.25 * riseDeg, 0.4 * _minimumDeg)) {
      return _endWhenEndless(ms);
    }
    _phase = LimbPhase.back;
    _troughDeg = double.infinity;
    return _comeBack(ms);
  }

  DetectedMovement? _comeBack(int ms) {
    final double angle = _signal.value;
    if (angle < _troughDeg) {
      _troughDeg = angle;
      _troughMs = ms;
    }
    final double rangeDeg = _peakDeg - _restDeg;
    final double leftDeg = angle - _restDeg;
    if (leftDeg <= math.max(0.25 * rangeDeg, 0.35 * _minimumDeg)) {
      return _end(MovementOutcome.counted, ms);
    }
    // People often rest higher after a movement than before it. The higher the
    // new position, the longer the rest that shows it.
    if (leftDeg <= 0.5 * rangeDeg) {
      final int restMs = leftDeg <= _nearRestDeg ? 800 : 3500;
      if (_signal.stillLevel(restMs, leastDeg) case final double level?) {
        return _endAtNewRest(MovementOutcome.counted, ms, level);
      }
    }
    if (angle - _troughDeg >= math.max(0.3 * rangeDeg, 0.4 * _minimumDeg)) {
      if (_troughDeg - _restDeg <= _nearRestDeg) {
        return _endAtNextStart(ms);
      }
      // The limb turned around on the way back and goes out again.
      _phase = LimbPhase.out;
      _raisePeak(ms);
    }
    return _endWhenEndless(ms);
  }

  /// Distance from rest at which the limb is as good as back, when the person
  /// turns or rests there.
  ///
  /// It is lower in an exercise with a restless picture, so that a half movement
  /// stays above it.
  double get _nearRestDeg {
    final double rangeDeg = _peakDeg - _restDeg;
    return math.min(0.3 * rangeDeg, 0.35 * rangeDeg - 0.3 * leastDeg);
  }

  void _raisePeak(int ms) {
    if (_signal.value <= _peakDeg) return;
    _peakDeg = _signal.value;
    _peakMs = ms;
  }

  /// Count the movement and begin the next one, which started before the limb
  /// was all the way back.
  DetectedMovement _endAtNextStart(int ms) {
    final DetectedMovement movement = _end(MovementOutcome.counted, _troughMs);
    _phase = LimbPhase.out;
    _beganMs = _troughMs;
    _lowDeg = _fromDeg = _troughDeg;
    _peakDeg = _signal.value;
    _peakMs = ms;
    _hiddenMs = 0;
    return movement;
  }

  DetectedMovement _endAtNewRest(
      MovementOutcome outcome, int ms, double level) {
    final DetectedMovement movement = _end(outcome, ms);
    _restDeg = _lowDeg = level;
    return movement;
  }

  /// Someone who holds still for a long time has taken a new position.
  DetectedMovement? _endWhenEndless(int ms) {
    if (_signal.stillLevel(newRestMs, leastDeg) case final double level?) {
      return _endAtNewRest(MovementOutcome.tooLong, ms, level);
    }
    return ms - _beganMs > longestMovementMs
        ? _end(MovementOutcome.tooLong, ms)
        : null;
  }

  /// Follow the resting position while the person is still.
  ///
  /// A slow movement is never followed, because its level changes within the
  /// time that has to be still.
  void _followRest() {
    final double angle = _signal.value;
    if (!_knowsRest) {
      if (_signal.stillLevel(600, leastDeg) case final double level?) {
        setRest(level);
      } else if (restIsLowest) {
        _restDeg = math.min(_restDeg, angle);
      }
      return;
    }
    if (restIsLowest && angle < _restDeg - _minimumDeg) {
      // The exercise began away from the resting position.
      if (_signal.stillLevel(700, leastDeg) case final double level?) {
        setRest(level);
      }
    } else if (_signal.stillLevel(2500, leastDeg) case final double level?) {
      setRest(level);
    } else if (_signal.stillLevel(1200, leastDeg) case final double level?
        when (level - _restDeg).abs() < 0.35 * _minimumDeg) {
      _restDeg += 0.05 * (level - _restDeg);
    }
  }

  DetectedMovement _end(MovementOutcome outcome, int ms) {
    // The limits use the resting position. The measurement uses the lowest
    // angle before the top, which can be lower.
    double lowDeg = _restDeg;
    if (restIsLowest) {
      for (final (int t, double angle) in _signal.recent) {
        if (t > _endedMs && t <= _peakMs) lowDeg = math.min(lowDeg, angle);
      }
    }
    // Both ends are where the movement crossed a fifth of its own range, so
    // the pace of a small movement is comparable with that of a large one.
    final double edgeDeg = lowDeg + movementEdgeShare * (_peakDeg - lowDeg);
    int startMs = _beganMs;
    int endMs = ms;
    for (final (int t, double angle) in _signal.recent) {
      if (t <= _peakMs) {
        if (angle < edgeDeg) startMs = t;
      } else if (t <= ms && angle <= edgeDeg) {
        endMs = t;
        break;
      }
    }
    final DetectedMovement movement = DetectedMovement(
      outcome: outcome == MovementOutcome.counted &&
              endMs - startMs < shortestMovementMs
          ? MovementOutcome.tooBrief
          : outcome,
      side: side,
      startMs: startMs,
      peakMs: _peakMs,
      endMs: endMs,
      restDeg: lowDeg,
      excursionDeg: _peakDeg - lowDeg,
      hiddenShare: _hiddenMs / math.max(1, endMs - startMs),
    );
    _phase = LimbPhase.rest;
    _lowDeg = _signal.value;
    _endedMs = endMs;
    return movement;
  }

  /// Time without a change that shows that the limb stays at the top.
  static const int _topMs = 400;
}
