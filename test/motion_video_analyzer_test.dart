import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';

const MethodChannel _channel = MethodChannel('test/motion_video');

/// Landmarks of a standing person centred at [x]. Every landmark sits on the
/// torso line, and the raised right wrist (16) tells the sides apart.
List<Map<String, double>> _landmarks({double x = 0.5, double torso = 0.3}) {
  final double top = 0.5 - torso / 2;
  return List<Map<String, double>>.generate(33, (int index) {
    final bool right = index > 10 && index.isEven;
    return <String, double>{
      'x': x + (index > 10 ? (right ? -0.05 : 0.05) : 0),
      'y': index <= 10
          ? top - 0.1
          : index == 16
          ? 0.1
          : index < 23
          ? top
          : index < 25
          ? top + torso
          : 0.9,
      'z': 0,
      'visibility': 0.95,
      'presence': 0.95,
    };
  });
}

Map<String, Object?> _person({double x = 0.5, double torso = 0.3}) =>
    <String, Object?>{
      'landmarks': _landmarks(x: x, torso: torso),
      'worldLandmarks': _landmarks(x: x, torso: torso),
    };

Map<String, Object?> _frame(
  int ms, [
  List<Map<String, Object?>> people = const [],
]) => <String, Object?>{
  'timestampMs': ms,
  'inferenceMs': 5.0,
  'poseCount': people.length,
  'landmarks': null,
  'worldLandmarks': null,
  if (people.isNotEmpty) ...people.first,
  if (people.length > 1) 'others': people.sublist(1),
};

Map<String, Object?> _video({bool trimmed = false, bool mirrored = false}) =>
    <String, Object?>{
      'width': 480.0,
      'height': 640.0,
      'durationMs': trimmed ? 200000 : 4000,
      'analyzedDurationMs': trimmed ? 180000 : 4000,
      'trimmed': trimmed,
      'displayedMirrored': mirrored,
    };

Map<String, Object?> _chunk(
  List<Map<String, Object?>> frames, {
  double progress = 1,
  bool done = true,
}) => <String, Object?>{'frames': frames, 'progress': progress, 'done': done};

void main() {
  final TestDefaultBinaryMessenger messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final List<MethodCall> calls = <MethodCall>[];

  void handle(FutureOr<Object?> Function(MethodCall call) handler) {
    calls.clear();
    messenger.setMockMethodCallHandler(_channel, (MethodCall call) async {
      calls.add(call);
      return handler(call);
    });
  }

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  MotionVideoAnalyzer analyzer() =>
      MotionVideoAnalyzer(channel: _channel, modelPath: () async => 'model');

  Future<MotionVideoAnalysis> resultOf(
    Stream<MotionVideoAnalysisEvent> stream,
  ) async => (await stream.last as MotionVideoAnalysisCompleted).analysis;

  Matcher failsWith(MotionVideoFailure failure) => throwsA(
    isA<MotionVideoAnalysisException>().having(
      (e) => e.failure,
      'failure',
      failure,
    ),
  );

  test('reports progress and returns samples in playback time', () async {
    final List<Map<String, Object?>> chunks = <Map<String, Object?>>[
      _chunk(
        [
          _frame(0, [_person()]),
          _frame(50, [_person()]),
        ],
        progress: 0.5,
        done: false,
      ),
      _chunk([
        _frame(100, [_person()]),
        _frame(150),
      ]),
    ];
    handle(
      (call) => switch (call.method) {
        'startVideoAnalysis' => _video(trimmed: true),
        _ => chunks.removeAt(0),
      },
    );
    final List<MotionVideoAnalysisEvent> events = await analyzer()
        .analyze('/clip.mp4')
        .toList();

    expect(
      events.whereType<MotionVideoAnalysisProgress>().map((e) => e.fraction),
      <double>[0.5 * 0.99, 0.99, 1],
    );
    final MotionVideoAnalysis video =
        (events.last as MotionVideoAnalysisCompleted).analysis;
    expect(video.samples.map((s) => s.detection.timestampMs), <int>[
      0,
      50,
      100,
      150,
    ]);
    expect(video.effectiveFps, 20);
    expect(video.trimmed, isTrue);
    expect(video.duration, const Duration(minutes: 3));
    expect(video.personCoverage, 0.75);
    expect(video.samples.first.frameWidth, 480);

    final ExerciseSpec spec = exerciseSpecById('sit_to_stand');
    final List<PoseFrame> frames = video.frames;
    expect(frames.map((f) => f.landmarks != null), [true, true, true, false]);
    expect(video.framingProblemFor(spec), MotionFramingStatus.lookingForPerson);
    expect(video.framingProblemFor(spec, requiredCoverage: 0.7), isNull);
    expect((calls.first.arguments as Map)['path'], '/clip.mp4');
    expect((calls.first.arguments as Map)['modelPath'], 'model');
  });

  test('maps native error codes', () async {
    for (final (String code, MotionVideoFailure failure) in const [
      ('UNREADABLE_FILE', MotionVideoFailure.unreadableFile),
      ('NO_VIDEO_TRACK', MotionVideoFailure.noVideoTrack),
      ('TOO_SHORT', MotionVideoFailure.tooShort),
      ('CANCELLED', MotionVideoFailure.cancelled),
      ('MODEL_FAILED', MotionVideoFailure.modelFailed),
    ]) {
      handle((_) => throw PlatformException(code: code));
      await expectLater(
        analyzer().analyze('/clip.mp4').drain<void>(),
        failsWith(failure),
      );
    }
  });

  test('a video with no people, or only noise, reports no person', () async {
    for (final int noisy in <int>[0, 2]) {
      handle(
        (call) => call.method == 'startVideoAnalysis'
            ? _video()
            : _chunk([
                for (int i = 0; i < 80; i += 1)
                  _frame(i * 50, i < noisy ? [_person()] : const []),
              ]),
      );
      await expectLater(
        analyzer().analyze('/clip.mp4').drain<void>(),
        failsWith(MotionVideoFailure.noPersonFound),
      );
    }
  });

  test('a second analysis cancels the first', () async {
    final Completer<Map<String, Object?>> firstChunk = Completer();
    handle((call) {
      final Object? id = (call.arguments as Map)['analysisId'];
      final Object? firstId = (calls.first.arguments as Map)['analysisId'];
      return switch (call.method) {
        'startVideoAnalysis' => _video(),
        'cancelVideoAnalysis' => null,
        _ =>
          id == firstId
              ? firstChunk.future
              : _chunk([
                  _frame(0, [_person()]),
                ]),
      };
    });
    final MotionVideoAnalyzer subject = analyzer();
    final Future<void> first = expectLater(
      subject.analyze('/first.mp4').drain<void>(),
      failsWith(MotionVideoFailure.cancelled),
    );
    await pumpEventQueue();
    final MotionVideoAnalysis second = await resultOf(
      subject.analyze('/second.mp4'),
    );
    await first;
    expect(second.samples, hasLength(1));
    expect(calls.map((c) => c.method), contains('cancelVideoAnalysis'));
    // A late native reply must not reach the closed stream.
    firstChunk.complete(
      _chunk([
        _frame(0, [_person()]),
      ]),
    );
    await pumpEventQueue();
  });

  test('cancelling the subscription stops the native work', () async {
    handle(
      (call) => switch (call.method) {
        'startVideoAnalysis' => _video(),
        'cancelVideoAnalysis' => null,
        // Reply from the event loop, as a real platform channel does.
        _ => Future<Object?>.delayed(
          const Duration(milliseconds: 1),
          () => _chunk(
            [
              _frame(0, [_person()]),
            ],
            progress: 0.1,
            done: false,
          ),
        ),
      },
    );
    final StreamSubscription<MotionVideoAnalysisEvent> subscription = analyzer()
        .analyze('/clip.mp4')
        .listen((_) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await subscription.cancel();
    await pumpEventQueue();
    final int settled = calls.length;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls.length, settled);
    expect(calls.where((c) => c.method == 'cancelVideoAnalysis'), hasLength(1));
  });

  group('periodic person check', () {
    // Track the bystander, while the checks also see a larger person.
    Map<String, Object?> frame(int ms, {required bool wrongPerson}) {
      final Map<String, Object?> main = _person(x: 0.7);
      final Map<String, Object?> other = _person(x: 0.2, torso: 0.2);
      return <String, Object?>{
        ..._frame(ms, [if (wrongPerson) other else main]),
        'check': _frame(ms, [other, main]),
      };
    }

    Future<MotionVideoAnalysis> analyze({required bool wrongPerson}) {
      handle((call) {
        if (call.method == 'startVideoAnalysis') return _video();
        final MethodCall start = calls.lastWhere(
          (c) => c.method == 'startVideoAnalysis',
        );
        return (start.arguments as Map)['people'] == 1
            ? _chunk([
                for (int i = 0; i < 4; i += 1)
                  frame(i * 1000, wrongPerson: wrongPerson),
              ])
            : _chunk([
                for (int i = 0; i < 4; i += 1)
                  _frame(i * 1000, [
                    _person(x: 0.2, torso: 0.2),
                    _person(x: 0.7),
                  ]),
              ]);
      });
      return resultOf(analyzer().analyze('/clip.mp4'));
    }

    int starts() => calls.where((c) => c.method == 'startVideoAnalysis').length;

    test('keeps the fast pass when it follows the main person', () async {
      final MotionVideoAnalysis video = await analyze(wrongPerson: false);
      expect(starts(), 1);
      expect(video.otherPeopleVisible, isTrue);
      expect(video.samples.first.detection.normalizedLandmarks![0].x, 0.7);
    });

    test('tracks two people when the fast pass follows a bystander', () async {
      final MotionVideoAnalysis video = await analyze(wrongPerson: true);
      expect(starts(), 2);
      expect(
        video.samples.map((s) => s.detection.normalizedLandmarks![0].x),
        everyElement(0.7),
      );
    });
  });

  group('mirroring', () {
    Future<MotionPoseDetection> analyzeOne({
      required bool displayedMirrored,
      required MotionVideoSource source,
    }) async {
      handle(
        (call) => call.method == 'startVideoAnalysis'
            ? _video(mirrored: displayedMirrored)
            : _chunk([
                _frame(0, [_person(x: 0.3)]),
              ]),
      );
      final MotionVideoAnalysis video = await resultOf(
        analyzer().analyze('/clip.mp4', source: source),
      );
      return video.samples.single.detection;
    }

    test('an in-app iOS front-camera file has its sides corrected', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final MotionPoseDetection detection = await analyzeOne(
        displayedMirrored: false,
        source: MotionVideoSource.inAppFrontCamera,
      );
      // The raised wrist moves from right (16) to left (15), in place.
      expect(detection.normalizedLandmarks![15].y, 0.1);
      expect(detection.normalizedLandmarks![15].x, closeTo(0.25, 1e-9));
      expect(detection.worldLandmarks![15].x, closeTo(-0.25, 1e-9));
    });

    test('the same file from Android is left alone', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final MotionPoseDetection detection = await analyzeOne(
        displayedMirrored: false,
        source: MotionVideoSource.inAppFrontCamera,
      );
      expect(detection.normalizedLandmarks![16].y, 0.1);
    });

    test('a mirroring display transform only moves image x', () async {
      final MotionPoseDetection detection = await analyzeOne(
        displayedMirrored: true,
        source: MotionVideoSource.other,
      );
      expect(detection.normalizedLandmarks![16].y, 0.1);
      expect(detection.normalizedLandmarks![16].x, closeTo(0.75, 1e-9));
      expect(detection.worldLandmarks![16].x, closeTo(0.25, 1e-9));
    });

    test('swapping sides twice restores every landmark', () {
      final MotionPoseDetection original = MotionPoseDetection.fromMap(
        _frame(0, [
          <String, Object?>{
            'landmarks': [
              for (int i = 0; i < 33; i += 1)
                {'x': i / 100, 'y': i / 10, 'z': 0.0},
            ],
            'worldLandmarks': _landmarks(),
          },
        ]),
      );
      final MotionPoseDetection swapped = original.withSidesSwapped(
        flipImageX: true,
      );
      // Pairs of the BlazePose layout, spot-checked across its regions.
      for (final (int left, int right) in const [
        (0, 0),
        (1, 4),
        (3, 6),
        (7, 8),
        (9, 10),
        (11, 12),
        (31, 32),
      ]) {
        expect(swapped.normalizedLandmarks![left].y, right / 10);
        expect(swapped.normalizedLandmarks![right].y, left / 10);
      }
      final MotionPoseDetection restored = swapped.withSidesSwapped(
        flipImageX: true,
      );
      for (int i = 0; i < 33; i += 1) {
        expect(restored.normalizedLandmarks![i].x, closeTo(i / 100, 1e-9));
        expect(restored.normalizedLandmarks![i].y, i / 10);
      }
    });
  });

  group('MotionPersonTracker', () {
    List<MotionPoseDetection> people(int ms, List<Map<String, Object?>> list) =>
        MotionPoseDetection.candidatesFromMap(_frame(ms, list));
    double noseX(MotionPoseDetection d) => d.normalizedLandmarks![0].x;

    test('keeps the main person when the order of detections changes', () {
      final tracker = MotionPersonTracker(aspectRatio: 1);
      for (int i = 0; i < 40; i += 1) {
        final main = _person(x: 0.7);
        final other = _person(x: 0.2, torso: 0.2);
        tracker.add(
          i * 50,
          // The bystander is alone in the first frames.
          people(
            i * 50,
            i < 5 ? [other] : (i.isEven ? [main, other] : [other, main]),
          ),
        );
      }
      final List<MotionPoseDetection> chosen = tracker.mainPerson();
      expect(chosen.take(5).every((d) => d.poseCount == 0), isTrue);
      expect(chosen.skip(5).map(noseX), everyElement(0.7));
      expect(chosen.skip(5).every((d) => d.poseCount == 1), isTrue);
      expect(tracker.framesWithOtherPeople, 35);
    });

    test('accepts the same person returning in another place', () {
      final tracker = MotionPersonTracker(aspectRatio: 1);
      for (int i = 0; i < 20; i += 1) {
        tracker.add(i * 50, people(i * 50, [_person(x: 0.1, torso: 0.15)]));
      }
      for (int i = 60; i < 70; i += 1) {
        tracker.add(i * 50, people(i * 50, [_person(x: 0.9, torso: 0.15)]));
      }
      expect(tracker.mainPerson().every((d) => d.hasCompletePose), isTrue);
    });
  });

  group('live bridge', () {
    Future<MotionPoseBridge> bridge(List<Map<String, Object?>> replies) async {
      handle((call) => call.method == 'detect' ? replies.removeAt(0) : null);
      final MotionPoseBridge subject = MotionPoseBridge(
        channel: _channel,
        modelPath: () async => 'model',
      );
      await subject.initialize();
      return subject;
    }

    // ignore: deprecated_member_use
    final CameraImage image = CameraImage.fromPlatformData(<String, Object?>{
      'width': 480,
      'height': 640,
      'format': 1111970369,
      'planes': [
        {'bytes': Uint8List(4), 'bytesPerRow': 1920, 'bytesPerPixel': 4},
      ],
    });

    Future<MotionPoseDetection> detect(MotionPoseBridge bridge, int ms) =>
        bridge.detect(
          image: image,
          sensorOrientation: 90,
          isFrontCamera: true,
          timestampMs: ms,
        );

    test('iOS frames are not rotated and lose their mirroring', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final subject = await bridge([
        _frame(0, [_person(x: 0.3)]),
      ]);
      final MotionPoseDetection detection = await detect(subject, 0);
      expect((calls.last.arguments as Map)['rotationDegrees'], 0);
      expect(detection.normalizedLandmarks![15].y, 0.1);
      expect(detection.normalizedLandmarks![15].x, closeTo(0.75, 1e-9));
    });

    test('Android frames keep the sensor rotation and their sides', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final subject = await bridge([
        _frame(0, [_person(x: 0.3)]),
      ]);
      final MotionPoseDetection detection = await detect(subject, 0);
      expect((calls.last.arguments as Map)['rotationDegrees'], 90);
      expect(detection.normalizedLandmarks![16].y, 0.1);
      expect(detection.normalizedLandmarks![16].x, closeTo(0.25, 1e-9));
    });

    test('follows the larger person and ignores a carer left alone', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final main = _person(x: 0.6);
      final carer = _person(x: 0.1, torso: 0.18);
      final subject = await bridge([
        _frame(0, [carer, main]),
        _frame(66, [main, carer]),
        _frame(132, [carer]),
        _frame(198, [carer, main]),
        // The main person has been gone for long enough to start over.
        _frame(2500, [carer]),
      ]);
      double? noseX(MotionPoseDetection d) => d.normalizedLandmarks?[0].x;
      expect(noseX(await detect(subject, 0)), 0.6);
      expect(noseX(await detect(subject, 66)), 0.6);
      expect(noseX(await detect(subject, 132)), isNull);
      final MotionPoseDetection back = await detect(subject, 198);
      expect(noseX(back), 0.6);
      expect(back.poseCount, 1);
      expect(noseX(await detect(subject, 2500)), 0.1);
    });

    test('two people of similar size are reported as two when both or neither '
        'are in the middle', () async {
      for (final (double, double) places in <(double, double)>[
        (0.2, 0.8),
        (0.4, 0.62),
      ]) {
        final subject = await bridge([
          _frame(0, [
            _person(x: places.$1),
            _person(x: places.$2, torso: 0.29),
          ]),
        ]);
        final MotionPoseDetection detection = await detect(subject, 0);
        expect(
          assessFraming(
            detection,
            exerciseSpecById('seated_bilateral_lateral_arm_raise'),
          ).status,
          MotionFramingStatus.multiplePeople,
        );
      }
    });

    test(
      'follows the person in the middle and not a helper beside them',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final person = _person(x: 0.45);
        final helper = _person(x: 0.85, torso: 0.32);
        final subject = await bridge([
          _frame(0, [helper, person]),
          _frame(66, [person, helper]),
          // The helper reaches over. The person is still the one to follow.
          _frame(132, [_person(x: 0.66, torso: 0.32), person]),
          _frame(198, [helper]),
        ]);
        double? noseX(MotionPoseDetection d) => d.normalizedLandmarks?[0].x;
        for (final int ms in <int>[0, 66, 132]) {
          final MotionPoseDetection detection = await detect(subject, ms);
          expect(noseX(detection), 0.45);
          expect(detection.poseCount, 1);
        }
        expect(noseX(await detect(subject, 198)), isNull);
      },
    );

    group('during an exercise', () {
      late MotionMainPersonLock lock;
      late int now;
      setUp(() {
        lock = MotionMainPersonLock();
        now = 0;
      });

      /// The nose of the person who is measured, after [ms] of these people.
      double? watch(
        List<({double x, double y, double torso})> people, {
        int ms = 66,
      }) {
        MotionPoseDetection? found;
        for (int passed = 0; passed < ms; passed += 66) {
          now += 66;
          found = lock.select(
            <MotionPoseDetection>[
              for (final (:double x, :double y, :double torso) in people)
                MotionPoseDetection.fromMap(<String, Object?>{
                  'timestampMs': now,
                  'poseCount': 1,
                  'landmarks': <Map<String, Object?>>[
                    for (final Map<String, Object?> mark in _landmarks(
                      x: x,
                      torso: torso,
                    ))
                      <String, Object?>{
                        ...mark,
                        'y': (mark['y']! as double) + y,
                      },
                  ],
                }),
            ],
            timestampMs: now,
            aspectRatio: 0.75,
          );
        }
        return found?.normalizedLandmarks?[0].x;
      }

      const person = (x: 0.5, y: 0.0, torso: 0.3);
      const helper = (x: 0.8, y: 0.0, torso: 0.3);

      test('a helper who stays is never measured', () {
        expect(watch(const [person, helper]), 0.5);
        lock.isHeld = true;
        expect(watch(const [person, helper], ms: 2000), 0.5);
        for (int second = 0; second < 10; second += 1) {
          expect(watch(const [helper], ms: 1000), isNull);
        }
        // Taking the place of the person changes nothing.
        for (final double x in const <double>[0.7, 0.6, 0.5]) {
          expect(watch([(x: x, y: 0.0, torso: 0.3)]), isNull);
        }
        // The camera may choose again once the exercise is paused.
        lock.isHeld = false;
        expect(watch(const [helper]), 0.8);
      });

      test('someone who comes in later is not measured either', () {
        expect(watch(const [person]), 0.5);
        lock.isHeld = true;
        expect(watch(const [], ms: 2000), isNull);
        expect(watch(const [helper], ms: 1000), isNull);
        expect(watch(const [person, helper]), 0.5);
      });

      test('the person is found again at once', () {
        expect(watch(const [person, helper]), 0.5);
        lock.isHeld = true;
        // Turned away for a moment, and a little to the side afterwards.
        expect(watch(const [helper], ms: 700), isNull);
        expect(watch(const [(x: 0.56, y: 0.02, torso: 0.28), helper]), 0.56);
        // Back in the chair after a longer absence.
        expect(watch(const [], ms: 5000), isNull);
        expect(watch(const [(x: 0.52, y: 0.02, torso: 0.31)]), 0.52);
        // Standing up moves the whole body within a second.
        for (int step = 0; step <= 12; step += 1) {
          expect(watch([(x: 0.52, y: -0.02 * step, torso: 0.3), helper]), 0.52);
        }
      });
    });
  });
}
