/// Why a movement that began was left out of the counted repetitions.
enum DiscardReason {
  /// Tracking was lost while the movement was in progress.
  trackingGap('tracking_gap'),

  /// The recording stopped during the movement.
  recordingEdge('recording_edge'),
  tooSmall('too_small'),
  tooQuick('too_quick'),
  tooSlow('too_slow'),

  /// Only one side moved in an exercise that uses both sides together. Such a
  /// repetition counts now, and stored reports can still hold the code.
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
