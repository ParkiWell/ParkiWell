import 'dart:async';
import 'dart:io';
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import 'motion_capture_driver.dart';
import 'motion_coach_session.dart';
import 'motion_exercise_catalog.dart';
import 'motion_pose_bridge.dart';
import 'motion_video_analyzer.dart';

/// A stand-in for the front camera on the iOS Simulator, which has none.
///
/// It plays the exercise video of the current exercise and delivers the
/// poses that the bundled model measures in it, so the coach reacts to a real
/// moving person. The first time through, the measured movement is made
/// smaller than the picture shows, so the coach has something to correct. A
/// recording is a copy of the video. Exercises without a video play the arm
/// raise, which the coach does not count.
///
/// Debug builds on the simulator use it. A phone always uses its camera.
class SimulatedMotionCamera implements MotionCaptureDriver {
  SimulatedMotionCamera({
    required this.currentExercise,
    this.movementSize,
    this.label = 'Simulated camera',
  });

  static bool get isNeeded =>
      kDebugMode &&
      !kIsWeb &&
      Platform.isIOS &&
      // The simulator keeps an app's files under this folder on the Mac.
      Directory.systemTemp.path.contains('/CoreSimulator/');

  static const String _fallbackExercise = 'seated_bilateral_lateral_arm_raise';

  /// The upright picture is this wide for its height, as a phone's is. The
  /// wide video sits in the middle of it.
  static const double _portrait = 3 / 4;
  static const double _smallMovement = 0.55;
  static const int _frameWidth = 648;
  static const int _frameHeight = 864;

  static final Map<String, _Clip> _clips = <String, _Clip>{};

  final MotionExerciseDefinition Function() currentExercise;

  /// Sets the size of the measured movement, where 1 is the size in the video.
  /// The default is a small first movement and full ones after it.
  final double Function()? movementSize;

  /// Says in the picture that no camera is in use. Null leaves it out, for the
  /// store screens, which name the source of the video beside the phone.
  final String? label;

  final Stopwatch _clock = Stopwatch();
  final ValueNotifier<VideoPlayerController?> _picture =
      ValueNotifier<VideoPlayerController?>(null);
  MotionSampleCallback? _onSample;
  Timer? _frames;
  _Clip? _clip;
  String? _wanted;
  Duration _lastPosition = Duration.zero;
  bool _firstPass = true;
  bool _recording = false;
  bool _isMeasuring = true;
  bool _disposed = false;

  @override
  bool get isInitialized => _picture.value != null;

  @override
  bool get isRecording => _recording;

  @override
  double get aspectRatio => 1 / _portrait;

  @override
  Future<void> initialize(
    MotionSampleCallback onSample, {
    VoidCallback? onPersistentFailure,
  }) async {
    _onSample = onSample;
    await _show(currentExercise());
    if (_disposed) return;
    _clock.start();
    _frames = Timer.periodic(const Duration(milliseconds: 40), (_) => _tick());
  }

  Future<void> _show(MotionExerciseDefinition exercise) async {
    final MotionExerciseDefinition source = exercise.demoVideoAsset == null
        ? motionExerciseById(_fallbackExercise)
        : exercise;
    _wanted = exercise.exerciseId;
    final _Clip clip = _clips[source.exerciseId] ??= await _Clip.measure(
      source,
    );
    final VideoPlayerController player = VideoPlayerController.file(clip.file);
    await player.initialize();
    await player.setVolume(0);
    await player.setLooping(true);
    if (_disposed || _wanted != exercise.exerciseId) {
      await player.dispose();
      return;
    }
    final VideoPlayerController? previous = _picture.value;
    _firstPass = true;
    _lastPosition = Duration.zero;
    _clip = clip;
    _picture.value = player;
    await previous?.dispose();
    if (!_disposed) await player.play();
  }

  void _tick() {
    final MotionExerciseDefinition exercise = currentExercise();
    if (exercise.exerciseId != _wanted) unawaited(_show(exercise));
    final VideoPlayerController? player = _picture.value;
    final _Clip? clip = _clip;
    if (player == null || clip == null) return;
    final Duration position = player.value.position;
    if (_recording && position < _lastPosition) _firstPass = false;
    _lastPosition = position;
    if (!_isMeasuring) return;
    _onSample?.call(
      MotionPoseSample(
        detection: clip.at(
          position,
          size: movementSize?.call() ?? (_firstPass ? _smallMovement : 1),
          timestampMs: _clock.elapsedMilliseconds,
        ),
        frameWidth: _frameWidth,
        frameHeight: _frameHeight,
      ),
    );
  }

  @override
  Widget buildPreview() => ColoredBox(
    color: const Color(0xFF111827),
    child: Stack(
      fit: StackFit.expand,
      children: <Widget>[
        // People see themselves mirrored in a front camera.
        Transform.flip(
          flipX: true,
          child: ValueListenableBuilder<VideoPlayerController?>(
            valueListenable: _picture,
            builder: (_, VideoPlayerController? player, _) => player == null
                ? const SizedBox.shrink()
                : Center(
                    child: AspectRatio(
                      aspectRatio: player.value.aspectRatio,
                      child: VideoPlayer(player),
                    ),
                  ),
          ),
        ),
        if (label case final String label)
          Align(
            alignment: const Alignment(0, 0.86),
            child: Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
      ],
    ),
  );

  @override
  void keepPerson({required bool isOn}) {
    // The video shows one person.
  }

  @override
  void setMeasuring({required bool isOn}) => _isMeasuring = isOn;

  @override
  Future<void> startRecording() async => _recording = true;

  @override
  Future<void> pauseRecording() async {}

  @override
  Future<void> resumeRecording() async {}

  @override
  Future<String> stopRecording() async {
    _recording = false;
    final Directory directory = await getTemporaryDirectory();
    final String name = DateTime.now().microsecondsSinceEpoch.toString();
    final File copy = await _clip!.file.copy('${directory.path}/$name.mp4');
    return copy.path;
  }

  @override
  Future<void> cancelRecording() async => _recording = false;

  @override
  Future<void> dispose() async {
    _disposed = true;
    _onSample = null;
    _frames?.cancel();
    _clock.stop();
    final VideoPlayerController? player = _picture.value;
    _picture.value = null;
    await player?.dispose();
  }
}

/// One exercise video with the poses measured in it.
class _Clip {
  const _Clip(this.file, this.samples);

  final File file;
  final List<MotionPoseSample> samples;

  static Future<_Clip> measure(MotionExerciseDefinition exercise) async {
    final ByteData data = await rootBundle.load(exercise.demoVideoAsset!);
    final Directory directory = await getTemporaryDirectory();
    final File file = File(
      '${directory.path}/simulated_${exercise.exerciseId}.mp4',
    );
    await file.writeAsBytes(Uint8List.sublistView(data), flush: true);
    final MotionVideoAnalysisEvent last = await MotionVideoAnalyzer()
        .analyze(file.path)
        .last;
    return _Clip(file, (last as MotionVideoAnalysisCompleted).analysis.samples);
  }

  /// The pose at [position], placed in the upright picture, with every joint
  /// at [size] times its distance from the first pose.
  MotionPoseDetection at(
    Duration position, {
    required double size,
    required int timestampMs,
  }) {
    final int time = position.inMilliseconds;
    int low = 0;
    int high = samples.length - 1;
    while (low < high) {
      final int middle = (low + high) >> 1;
      samples[middle].detection.timestampMs < time
          ? low = middle + 1
          : high = middle;
    }
    final MotionPoseSample sample = samples[low];
    final double height =
        SimulatedMotionCamera._portrait *
        sample.frameHeight /
        sample.frameWidth;
    final double top = (1 - height) / 2;
    final MotionPoseDetection rest = samples.first.detection;
    List<MotionPoseLandmark>? resized(
      List<MotionPoseLandmark>? marks,
      List<MotionPoseLandmark>? from,
    ) => marks == null || from == null || size == 1
        ? marks
        : <MotionPoseLandmark>[
            for (int i = 0; i < marks.length; i += 1)
              MotionPoseLandmark(
                x: lerpDouble(from[i].x, marks[i].x, size)!,
                y: lerpDouble(from[i].y, marks[i].y, size)!,
                z: lerpDouble(from[i].z, marks[i].z, size)!,
                visibility: marks[i].visibility,
                presence: marks[i].presence,
              ),
          ];
    return MotionPoseDetection(
      timestampMs: timestampMs,
      inferenceMs: sample.detection.inferenceMs,
      poseCount: sample.detection.poseCount,
      worldLandmarks: resized(
        sample.detection.worldLandmarks,
        rest.worldLandmarks,
      ),
      normalizedLandmarks: <MotionPoseLandmark>[
        for (final MotionPoseLandmark mark
            in resized(
                  sample.detection.normalizedLandmarks,
                  rest.normalizedLandmarks,
                ) ??
                const <MotionPoseLandmark>[])
          MotionPoseLandmark(
            x: mark.x,
            y: lerpDouble(top, top + height, mark.y)!,
            z: mark.z,
            visibility: mark.visibility,
            presence: mark.presence,
          ),
      ],
    );
  }
}
