import 'package:motion_engine/motion_engine.dart';
import 'package:test/test.dart';

import 'support/motion_fixtures.dart';

Map<String, Object?> _metrics(Map<String, Object?> document) =>
    document['metrics']! as Map<String, Object?>;

Object? _value(Map<String, Object?> document, String metric) =>
    (_metrics(document)[metric]! as Map<String, Object?>)['value'];

void main() {
  test('a tracking dropout cannot create a small final repetition', () {
    final List<PoseFrame> frames = armRaises(
      List<ArmRep>.filled(5, const ArmRep()),
      // One second is lost near the top of the second and fourth raises.
      visibleAt: (int t) =>
          !(t > 9600 && t < 10600) && !(t > 22600 && t < 23600),
    );
    final Map<String, Object?> document = analyzeFrames(frames, armRaise);

    expect(_value(document, 'rep_count'), 3);
    expect(
      _value(document, 'amplitude_sequence_last_first_ratio'),
      closeTo(1, 0.03),
    );
    final List<Object?> discarded =
        _metrics(document)['discarded_repetitions']! as List<Object?>;
    expect(discarded, hasLength(2));
    expect(
      discarded
          .map((Object? value) => (value! as Map<String, Object?>)['reason']),
      everyElement('tracking_gap'),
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
    final Map<String, Object?> document = analyzeFrames(
      withJumps(
        armRaises(List<ArmRep>.filled(5, const ArmRep())),
        (int t) => (t - 1000).abs() < 17 || (t - 10200).abs() < 17,
      ),
      armRaise,
    );
    final Map<String, Object?> session =
        document['session']! as Map<String, Object?>;

    expect(session['confidence'], 'partial');
    expect(session['reason_codes'], contains('pose_discontinuity'));
    expect(_value(document, 'rep_count'), 5);
  });

  test('a skeleton that leaves for a while costs one repetition', () {
    final Map<String, Object?> document = analyzeFrames(
      withJumps(
        armRaises(List<ArmRep>.filled(5, const ArmRep())),
        (int t) => t > 9800 && t < 10400,
      ),
      armRaise,
    );
    expect(_value(document, 'rep_count'), 4);
    expect(
      _value(document, 'amplitude_sequence_last_first_ratio'),
      closeTo(1, 0.03),
    );
  });

  test('a camera that delivers 15 frames per second is accepted', () {
    // Rounded 15 fps timestamps have a median interval of 67 ms, which reads
    // as 14.9 Hz against the template minimum of 15 Hz.
    final Map<String, Object?> document = analyzeFrames(
      armRaises(List<ArmRep>.filled(4, const ArmRep()), framesPerSecond: 15),
      armRaise,
    );
    expect(_value(document, 'rep_count'), 4);

    final Map<String, Object?> slow = analyzeFrames(
      armRaises(List<ArmRep>.filled(4, const ArmRep()), framesPerSecond: 9),
      armRaise,
    );
    expect(_value(slow, 'rep_count'), isNull);
  });

  for (final String exerciseId in exerciseRegistry.keys) {
    test('$exerciseId is analyzed offline against its own template', () {
      final Map<String, Object?> document = analyzeFrames(
        analytic(exerciseId),
        exerciseId,
      );
      expect(
        (document['session']! as Map<String, Object?>)['confidence'],
        'high',
      );
      expect(_value(document, 'rep_count'), greaterThanOrEqualTo(3));
    });
  }
}
