import 'package:motion_engine/motion_engine.dart';
import 'package:test/test.dart';

import 'support/motion_fixtures.dart';

MovementComparison _compare(List<PoseFrame> frames, String exerciseId) =>
    compareToReference(frames: frames, template: templateFor(exerciseId));

final List<ArmRep> _five = List<ArmRep>.filled(5, const ArmRep());

void main() {
  test('a repetition whose top was hidden counts without a measurement', () {
    final MovementComparison comparison = _compare(
      armRaises(
        _five,
        // The tops of the second and the fourth raise are out of view.
        visibleAt: (int t) =>
            !(t > 9000 && t < 11200) && !(t > 21800 && t < 24000),
      ),
      armRaise,
    );
    expect(comparison.countedRepetitions, 5);
    expect(
      comparison.unseen.map((UnseenRepetition repetition) => repetition.index),
      <int>[2, 4],
    );
    // A hidden top looks like a smaller range, so it stays out of the averages.
    for (final RepetitionComparison repetition in comparison.repetitions) {
      expect(repetition.rangeRatio, closeTo(comparison.rangeRatio!, 0.03));
    }
  });

  test('a movement that began before a long gap does not count', () {
    final MovementComparison comparison = _compare(
      armRaises(_five, visibleAt: (int t) => !(t > 9600 && t < 13600)),
      armRaise,
    );
    expect(comparison.countedRepetitions, 4);
    expect(
      comparison.discarded.map((DiscardedMovement movement) => movement.reason),
      contains(DiscardReason.trackingGap),
    );
  });

  List<PoseFrame> withJumps(List<PoseFrame> frames, bool Function(int) at) =>
      <PoseFrame>[
        for (final PoseFrame frame in frames)
          if (!at(frame.timestampMs))
            frame
          else
            PoseFrame(
              timestampMs: frame.timestampMs,
              landmarks: <PoseLandmark>[
                for (final PoseLandmark point in frame.landmarks!)
                  PoseLandmark(
                    position: Vector3(
                      point.position!.y * 2,
                      point.position!.x * 2,
                      point.position!.z + 1,
                    ),
                    visibility: 1,
                  ),
              ],
            ),
      ];

  test('a single misplaced frame is bridged and lowers the confidence', () {
    final MovementComparison comparison = _compare(
      withJumps(
        armRaises(_five),
        (int t) => (t - 1000).abs() < 17 || (t - 10200).abs() < 17,
      ),
      armRaise,
    );
    expect(comparison.countedRepetitions, 5);
    expect(comparison.confidence, ConfidenceLevel.partial);
    expect(comparison.reasons, contains(ReasonCode.poseDiscontinuity));
  });

  test('a skeleton that leaves for a while adds no repetition', () {
    final MovementComparison comparison = _compare(
      withJumps(armRaises(_five), (int t) => t > 9800 && t < 10400),
      armRaise,
    );
    expect(comparison.countedRepetitions, 5);
    for (final RepetitionComparison repetition in comparison.repetitions) {
      expect(repetition.rangeRatio, closeTo(comparison.rangeRatio!, 0.03));
    }
  });

  test('ten frames per second are enough', () {
    for (final double rate in <double>[9, 10, 15, 30]) {
      final MovementComparison comparison =
          _compare(armRaises(_five, framesPerSecond: rate), armRaise);
      expect(comparison.repetitions, hasLength(5), reason: '$rate');
      expect(comparison.confidence, ConfidenceLevel.high, reason: '$rate');
    }
  });

  for (final String exerciseId in exerciseRegistry.keys) {
    test('$exerciseId is compared with its own reference', () {
      final MovementComparison comparison =
          _compare(analytic(exerciseId), exerciseId);
      expect(comparison.confidence, ConfidenceLevel.high);
      expect(comparison.repetitions.length, greaterThanOrEqualTo(3));
    });
  }
}
