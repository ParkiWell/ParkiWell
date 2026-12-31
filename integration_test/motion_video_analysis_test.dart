import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';
import 'package:path_provider/path_provider.dart';

/// Directory with the ffmpeg fixtures listed in [_fixtureHelp]. Tests that
/// need them are skipped when it is not set.
const String _fixtures = String.fromEnvironment('MOTION_VIDEO_FIXTURES');
const String _fixtureHelp =
    'Pass --dart-define=MOTION_VIDEO_FIXTURES=<dir>. Create the files from '
    'standing_side_leg_raise.demo.mp4 with ffmpeg: rotated90, rotated180 and '
    'rotated270 (turned pixels plus -display_rotation metadata), '
    'display_mirrored (-display_hflip), pixels_mirrored (-vf hflip), hevc (8-bit), '
    'hevc_hlg (10-bit), '
    'fps240, vfr, long (over 3 minutes), short (2 s), truncated, garbage, '
    'nobody (testsrc2), audio_only.m4a and bystander_first (the instructor '
    'covered with drawbox for 4 s).';

const List<String> _clips = <String>[
  'seated_bilateral_elbow_flexion',
  'seated_bilateral_forward_reach',
  'seated_bilateral_lateral_arm_raise',
  'sit_to_stand',
  'standing_heel_raise',
  'standing_hip_flexion',
  'standing_knee_flexion',
  'standing_side_leg_raise',
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final bool native = Platform.isAndroid || Platform.isIOS;
  final MotionReferenceLibrary library = MotionReferenceLibrary();

  for (final String clip in _clips) {
    testWidgets('analyses the bundled $clip video', (tester) async {
      final String path = await _installClip(clip);
      final Stopwatch clock = Stopwatch()..start();
      final MotionVideoAnalysis video = await _analyze(path);
      clock.stop();

      final ExerciseSpec spec = exerciseSpecById(clip);
      final List<PoseFrame> frames = video.frames;
      final int usable = frames.where((f) => f.landmarks != null).length;
      final MotionAnalysisResult result = await const MotionCoachAnalyzer()
          .analyze(
            frames: frames,
            width: video.width,
            height: video.height,
            template: await library.templateFor(clip),
          );
      final double seconds = video.duration.inMilliseconds / 1000;
      debugPrint(
        'VIDEO $clip: ${video.samples.length} frames, '
        '${video.effectiveFps.toStringAsFixed(1)} fps, '
        'person ${_percent(video.personCoverage)}, '
        'usable ${_percent(usable / frames.length)}, '
        'others ${video.otherPeopleVisible}, '
        'upright ${_percent(_upright(video))}, '
        '${(clock.elapsedMilliseconds / 1000 / seconds).toStringAsFixed(2)} '
        's per video second, '
        'problem ${video.framingProblemFor(spec)?.name}, '
        'engine ${result.repCount} reps ${result.sessionConfidence} '
        '${result.reasonCodes}',
      );

      // iOS reports the clean aperture, one pixel narrower than the pixels.
      expect(video.width, closeTo(648, 1));
      expect(video.height, 480);
      expect(video.trimmed, isFalse);
      expect(video.effectiveFps, greaterThanOrEqualTo(20));
      _expectTimestamps(video);
      expect(video.personCoverage, greaterThan(0.95));
      expect(_upright(video), greaterThan(0.98));
    }, skip: !native);
  }

  testWidgets('follows the instructor when a second person is in shot', (
    tester,
  ) async {
    final MotionVideoAnalysis video = await _analyze(
      await _installClip('standing_side_leg_raise'),
    );
    expect(video.otherPeopleVisible, isTrue);
    expect(_raisedLeg(video), 'right');
    // The instructor stands right of the assistant after the opening cut.
    final Iterable<double> noses = video.samples
        .where((s) => s.detection.timestampMs > 1000)
        .where((s) => s.detection.hasCompletePose)
        .map((s) => s.detection.normalizedLandmarks![0].x);
    expect(noses.where((x) => x > 0.5).length / noses.length, 1);
  }, skip: !native);

  testWidgets(
    'live detection keeps an upright mirrored iOS buffer upright and puts '
    'the raised leg on the correct side',
    (tester) async {
      final bridge = MotionPoseBridge();
      await bridge.initialize();
      addTearDown(bridge.dispose);
      final bool ios = Platform.isIOS;
      // The iOS plugin delivers upright, mirrored front-camera buffers and
      // reports a 90 degree sensor. Android buffers match the raw sensor.
      final MotionPoseDetection detection = await bridge.detect(
        image: await _cameraFrame(ios: ios),
        sensorOrientation: ios ? 90 : 0,
        isFrontCamera: true,
        timestampMs: 0,
      );
      final List<MotionPoseLandmark> points = detection.normalizedLandmarks!;
      expect(points[0].y, lessThan(points[11].y), reason: 'nose, shoulder');
      expect(points[11].y, lessThan(points[23].y), reason: 'shoulder, hip');
      // She faces the camera with her right leg out, which is image left in
      // unmirrored coordinates.
      expect(points[12].x, lessThan(points[11].x), reason: 'right shoulder');
      expect(points[28].x, lessThan(points[24].x - 0.1), reason: 'right leg');
      expect((points[27].x - points[23].x).abs(), lessThan(0.1));
      final List<MotionPoseLandmark> world = detection.worldLandmarks!;
      expect(world[12].x, lessThan(world[11].x));
      expect(world[28].x, lessThan(world[24].x - 0.1));
      expect(
        assessFraming(
          detection,
          exerciseSpecById('standing_side_leg_raise'),
        ).isReady,
        isTrue,
      );
    },
    skip: !native,
  );

  group('prepared files', () {
    for (final (String name, MotionVideoSource source) in const [
      ('rotated90', MotionVideoSource.other),
      ('rotated180', MotionVideoSource.other),
      ('rotated270', MotionVideoSource.other),
      ('display_mirrored', MotionVideoSource.other),
      ('pixels_mirrored', MotionVideoSource.inAppFrontCamera),
      ('hevc', MotionVideoSource.other),
      ('hevc_hlg', MotionVideoSource.other),
      ('fps240', MotionVideoSource.other),
      ('vfr', MotionVideoSource.other),
    ]) {
      testWidgets('$name.mp4 stays upright with correct sides', (tester) async {
        // Only iOS records mirrored pixels and reads mirroring metadata.
        if (Platform.isAndroid && name.endsWith('mirrored')) return;
        final Stopwatch clock = Stopwatch()..start();
        final MotionVideoAnalysis video;
        try {
          video = await _analyze('$_fixtures/$name.mp4', source: source);
        } on MotionVideoAnalysisException catch (error) {
          // The Android emulator image has no working 10-bit HEVC decoder.
          if (Platform.isAndroid &&
              name == 'hevc_hlg' &&
              error.failure == MotionVideoFailure.unreadableFile) {
            markTestSkipped('No 10-bit HEVC decoder on this device.');
            return;
          }
          rethrow;
        }
        final double seconds = video.duration.inMilliseconds / 1000;
        debugPrint(
          'VIDEO $name: ${video.samples.length} frames, '
          '${video.width}x${video.height}, '
          '${video.effectiveFps.toStringAsFixed(1)} fps, '
          'person ${_percent(video.personCoverage)}, '
          'upright ${_percent(_upright(video))}, '
          'leg ${_raisedLeg(video)}, '
          '${(clock.elapsedMilliseconds / 1000 / seconds).toStringAsFixed(2)} '
          's per video second',
        );
        expect(video.width, greaterThan(video.height));
        _expectTimestamps(video);
        expect(video.personCoverage, greaterThan(0.95));
        expect(_upright(video), greaterThan(0.98));
        expect(_raisedLeg(video), 'right');
        final bool mirroredView = name.endsWith('mirrored');
        final Iterable<double> noses = video.samples
            .where((s) => s.detection.timestampMs > 1000)
            .where((s) => s.detection.hasCompletePose)
            .map((s) => s.detection.normalizedLandmarks![0].x);
        expect(
          noses.where((x) => mirroredView ? x < 0.5 : x > 0.5).length,
          noses.length,
          reason: 'image coordinates must match the displayed video',
        );
      });
    }

    testWidgets('switches from a bystander to the main person', (tester) async {
      // The instructor is covered for the first four seconds.
      final MotionVideoAnalysis video = await _analyze(
        '$_fixtures/bystander_first.mp4',
      );
      final List<double> noses = video.samples
          .where((s) => s.detection.hasCompletePose)
          .map((s) => s.detection.normalizedLandmarks![0].x)
          .toList();
      debugPrint(
        'VIDEO bystander_first: person ${_percent(video.personCoverage)}',
      );
      expect(noses.length, greaterThan(300));
      expect(noses, everyElement(greaterThan(0.5)));
    });

    testWidgets(
      'a long video is trimmed to three minutes',
      (tester) async {
        final Stopwatch clock = Stopwatch()..start();
        final MotionVideoAnalysis video = await _analyze('$_fixtures/long.mp4');
        debugPrint(
          'VIDEO long: ${video.samples.length} frames in '
          '${clock.elapsed.inSeconds} s',
        );
        expect(video.trimmed, isTrue);
        expect(video.duration, MotionVideoAnalyzer.maximumDuration);
        expect(video.sourceDuration.inSeconds, 217);
        expect(
          video.samples.last.detection.timestampMs,
          lessThanOrEqualTo(180000),
        );
        expect(video.samples.last.detection.timestampMs, greaterThan(179000));
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );

    for (final (String file, MotionVideoFailure failure) in const [
      ('garbage.mp4', MotionVideoFailure.unreadableFile),
      ('missing.mp4', MotionVideoFailure.unreadableFile),
      ('truncated.mp4', MotionVideoFailure.unreadableFile),
      ('audio_only.m4a', MotionVideoFailure.noVideoTrack),
      ('short.mp4', MotionVideoFailure.tooShort),
      ('nobody.mp4', MotionVideoFailure.noPersonFound),
    ]) {
      testWidgets('$file fails with ${failure.name}', (tester) async {
        await expectLater(
          _analyze('$_fixtures/$file'),
          throwsA(
            isA<MotionVideoAnalysisException>().having(
              (e) => e.failure,
              'failure',
              failure,
            ),
          ),
        );
      });
    }
  }, skip: !native || _fixtures.isEmpty ? _fixtureHelp : false);

  testWidgets(
    'cancelling stops quickly and a new analysis replaces the old one',
    (tester) async {
      final String path = await _installClip('sit_to_stand');
      final MotionVideoAnalyzer analyzer = MotionVideoAnalyzer();
      final Completer<Object> firstError = Completer<Object>();
      final Completer<void> firstProgress = Completer<void>();
      analyzer.analyze(path).listen((_) {
        if (!firstProgress.isCompleted) firstProgress.complete();
      }, onError: firstError.complete);
      await firstProgress.future;
      final Stopwatch clock = Stopwatch()..start();
      final Completer<void> secondProgress = Completer<void>();
      final StreamSubscription<MotionVideoAnalysisEvent> second = analyzer
          .analyze(path)
          .listen((_) {
            if (!secondProgress.isCompleted) secondProgress.complete();
          });
      expect(
        (await firstError.future as MotionVideoAnalysisException).failure,
        MotionVideoFailure.cancelled,
      );
      await secondProgress.future;
      debugPrint('VIDEO restart took ${clock.elapsedMilliseconds} ms');
      await second.cancel();
      // The native queue must be free for a complete run afterwards.
      expect((await _analyze(path)).personCoverage, greaterThan(0.95));
    },
    skip: !native,
  );
}

String _percent(double value) => '${(value * 100).toStringAsFixed(1)}%';

Future<String> _installClip(String clip) async {
  final Directory directory = await getTemporaryDirectory();
  final File file = File('${directory.path}/$clip.mp4');
  final ByteData data = await rootBundle.load(
    'assets/motion/videos/$clip.demo.mp4',
  );
  await file.writeAsBytes(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
  return file.path;
}

Future<MotionVideoAnalysis> _analyze(
  String path, {
  MotionVideoSource source = MotionVideoSource.other,
}) async {
  double progress = 0;
  MotionVideoAnalysis? result;
  await for (final MotionVideoAnalysisEvent event
      in MotionVideoAnalyzer().analyze(path, source: source)) {
    switch (event) {
      case MotionVideoAnalysisProgress(:final double fraction):
        expect(fraction, inInclusiveRange(progress, 1));
        progress = fraction;
      case MotionVideoAnalysisCompleted(:final analysis):
        result = analysis;
    }
  }
  expect(progress, 1);
  return result!;
}

void _expectTimestamps(MotionVideoAnalysis video) {
  final List<int> times = video.samples
      .map((s) => s.detection.timestampMs)
      .toList();
  for (int i = 1; i < times.length; i += 1) {
    expect(times[i], greaterThan(times[i - 1]));
  }
  expect(times.first, lessThan(100));
  expect(times.last, closeTo(video.duration.inMilliseconds, 200));
}

/// Fraction of detected frames with nose, shoulders, and hips in order.
double _upright(MotionVideoAnalysis video) {
  final List<List<MotionPoseLandmark>> poses = [
    for (final MotionPoseSample sample in video.samples)
      if (sample.detection.hasCompletePose)
        sample.detection.normalizedLandmarks!,
  ];
  return poses.where((p) => p[0].y < p[11].y && p[11].y < p[23].y).length /
      poses.length;
}

/// The leg held out to the side near the start of the side leg raise clip.
String _raisedLeg(MotionVideoAnalysis video) {
  final MotionPoseSample sample = video.samples.firstWhere(
    (s) => s.detection.timestampMs >= 500 && s.detection.hasCompletePose,
  );
  final List<MotionPoseLandmark> world = sample.detection.worldLandmarks!;
  final double left = (world[27].x - world[23].x).abs();
  final double right = (world[28].x - world[24].x).abs();
  return right > left ? 'right' : 'left';
}

/// A portrait frame of the side leg raise clip as a camera buffer.
Future<CameraImage> _cameraFrame({required bool ios}) async {
  final ui.Image image = await decodeImageFromList(
    base64Decode(_sideLegRaiseJpeg),
  );
  final int width = image.width;
  final int height = image.height;
  final Uint8List rgba = (await image.toByteData())!.buffer.asUint8List();
  if (ios) {
    final Uint8List bgra = Uint8List(width * height * 4);
    for (int y = 0; y < height; y += 1) {
      for (int x = 0; x < width; x += 1) {
        final int from = (y * width + x) * 4;
        final int to = (y * width + width - 1 - x) * 4;
        bgra[to] = rgba[from + 2];
        bgra[to + 1] = rgba[from + 1];
        bgra[to + 2] = rgba[from];
        bgra[to + 3] = 255;
      }
    }
    return _cameraImage(width, height, 1111970369, [(bgra, width * 4, 4)]);
  }

  final int chromaWidth = width ~/ 2;
  final Uint8List luma = Uint8List(width * height);
  final Uint8List blue = Uint8List(chromaWidth * (height ~/ 2));
  final Uint8List red = Uint8List(chromaWidth * (height ~/ 2));
  for (int y = 0; y < height; y += 1) {
    for (int x = 0; x < width; x += 1) {
      final int at = (y * width + x) * 4;
      final int r = rgba[at];
      final int g = rgba[at + 1];
      final int b = rgba[at + 2];
      final double value = 0.299 * r + 0.587 * g + 0.114 * b;
      luma[y * width + x] = value.round();
      if (y.isEven && x.isEven) {
        final int chroma = y ~/ 2 * chromaWidth + x ~/ 2;
        blue[chroma] = ((b - value) / 1.772 + 128).round().clamp(0, 255);
        red[chroma] = ((r - value) / 1.402 + 128).round().clamp(0, 255);
      }
    }
  }
  return _cameraImage(width, height, 35, [
    (luma, width, 1),
    (blue, chromaWidth, 1),
    (red, chromaWidth, 1),
  ]);
}

CameraImage _cameraImage(
  int width,
  int height,
  int format,
  List<(Uint8List, int, int)> planes,
) =>
    // These are the raw formats that the camera plugin supplies on each OS.
    // ignore: deprecated_member_use
    CameraImage.fromPlatformData(<String, Object?>{
      'width': width,
      'height': height,
      'format': format,
      'planes': [
        for (final (Uint8List bytes, int stride, int step) in planes)
          {'bytes': bytes, 'bytesPerRow': stride, 'bytesPerPixel': step},
      ],
    });

/// 180x240 crop of standing_side_leg_raise.demo.mp4 at 6.5 seconds. The
/// instructor faces the camera with her right leg raised.
const String _sideLegRaiseJpeg =
    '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'
    'nDyCxEoEwHliwmf/2Q==';
