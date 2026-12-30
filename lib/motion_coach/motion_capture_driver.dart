import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_logger.dart';
import 'motion_coach_session.dart';
import 'motion_pose_bridge.dart';

typedef MotionSampleCallback = void Function(MotionPoseSample sample);
typedef MotionCaptureDriverFactory = MotionCaptureDriver Function();

abstract interface class MotionCaptureDriver {
  bool get isInitialized;
  bool get isRecording;
  double get aspectRatio;

  /// [onPersistentFailure] fires once if pose detection keeps throwing frame
  /// after frame, or when no measurement arrives for a few seconds. Without it
  /// a broken detector or an interrupted camera is indistinguishable from "no
  /// person in view" and the screen waits forever.
  Future<void> initialize(
    MotionSampleCallback onSample, {
    VoidCallback? onPersistentFailure,
  });
  Widget buildPreview();

  /// Turns the pose model off while nobody needs its answer, such as during a
  /// pause. The camera stays open and its frames are dropped. It is on at
  /// first.
  void setMeasuring({required bool isOn});

  /// Measures nobody but the person followed so far, also after they were out
  /// of view. When it is off, as at first, someone else can take their place.
  void keepPerson({required bool isOn});

  /// Start recording while frames keep arriving. When this throws, frames
  /// still arrive, so coaching can go on without a recording.
  Future<void> startRecording();

  /// Hold the recording while frames keep arriving. The held time is left
  /// out of the file. Android 6 and older cannot do this and throw.
  Future<void> pauseRecording();
  Future<void> resumeRecording();
  Future<String> stopRecording();
  Future<void> cancelRecording();
  Future<void> dispose();
}

/// Notices that a running camera no longer delivers measurements.
///
/// A phone can take the camera away without an error, and a detector call can
/// fail to return. Everything in a session runs on frames, so only a clock
/// can tell.
class MotionFrameWatch {
  MotionFrameWatch(this._onSilence);

  /// Whole seconds without a measurement before the camera counts as stopped.
  static const int limitSeconds = 3;

  /// The same while the camera changes over to recording.
  static const int changeoverSeconds = 8;

  final VoidCallback _onSilence;
  Timer? _ticks;
  int _limit = limitSeconds;
  int _quietSeconds = 0;

  /// Starts to watch, or starts over with a new [limit].
  void start({int limit = limitSeconds}) {
    _limit = limit;
    _quietSeconds = 0;
    _ticks ??= Timer.periodic(const Duration(seconds: 1), (_) {
      final AppLifecycleState? app = WidgetsBinding.instance.lifecycleState;
      // The phone may hold the camera while a call or a system panel covers
      // the app, and it gives the camera back afterwards.
      if (app != null && app != AppLifecycleState.resumed) {
        _quietSeconds = 0;
        return;
      }
      _quietSeconds += 1;
      if (_quietSeconds <= _limit) return;
      stop();
      _onSilence();
    });
  }

  /// Call this for every measurement.
  void onFrame() => _quietSeconds = 0;

  void stop() {
    _ticks?.cancel();
    _ticks = null;
  }
}

/// Internal signal that [CameraMotionCaptureDriver.dispose] ran while
/// [CameraMotionCaptureDriver.initialize] was still between awaits.
class _DisposedDuringInitialize implements Exception {
  const _DisposedDuringInitialize();
}

class CameraMotionCaptureDriver implements MotionCaptureDriver {
  CameraMotionCaptureDriver({MotionPoseBridge? poseBridge})
    : _poseBridge = poseBridge ?? MotionPoseBridge();

  /// Consecutive detect() exceptions before the driver reports the detector
  /// as broken; roughly three seconds of frames at the low end of the
  /// supported rate. Detections that simply find nobody do not count.
  static const int persistentFailureThreshold = 45;

  final MotionPoseBridge _poseBridge;
  final AppLogger _logger = AppLogger();
  final Stopwatch _clock = Stopwatch();
  late final MotionFrameWatch _watch = MotionFrameWatch(
    () => _reportFailure('The camera stopped delivering frames'),
  );
  CameraController? _camera;
  CameraDescription? _description;
  MotionSampleCallback? _onSample;
  VoidCallback? _onPersistentFailure;
  Future<void>? _initialization;
  Future<void>? _disposal;
  Future<void>? _recordingStart;
  int _consecutiveDetectionFailures = 0;
  bool _persistentFailureReported = false;
  bool _processingFrame = false;
  bool _isMeasuring = true;
  bool _disposed = false;

  @override
  bool get isInitialized => _camera?.value.isInitialized == true;

  @override
  bool get isRecording => _camera?.value.isRecordingVideo == true;

  @override
  double get aspectRatio => _camera?.value.aspectRatio ?? 3 / 4;

  @override
  Future<void> initialize(
    MotionSampleCallback onSample, {
    VoidCallback? onPersistentFailure,
  }) {
    if (_disposed) {
      throw StateError('A disposed camera driver cannot be reused');
    }
    _onSample = onSample;
    _onPersistentFailure = onPersistentFailure;
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
      await _openCamera();
    } on _DisposedDuringInitialize {
      // The disposer waits for initialization before releasing resources.
    }
  }

  Future<void> _openCamera() async {
    final List<CameraDescription> cameras = await availableCameras();
    _throwIfDisposedDuringInitialize();
    final CameraDescription? frontCamera = cameras
        .where((camera) => camera.lensDirection == CameraLensDirection.front)
        .firstOrNull;
    if (frontCamera == null) {
      throw CameraException(
        'NoCamera',
        'No front-facing camera is available on this device.',
      );
    }
    _description = frontCamera;
    final CameraController controller = CameraController(
      frontCamera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: Platform.isIOS
          ? ImageFormatGroup.bgra8888
          : ImageFormatGroup.yuv420,
    );
    _camera = controller;
    await controller.initialize();
    _throwIfDisposedDuringInitialize();
    await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
    _throwIfDisposedDuringInitialize();
    await _poseBridge.initialize();
    _throwIfDisposedDuringInitialize();
    _clock.start();
    await controller.startImageStream(_handleImage);
    _throwIfDisposedDuringInitialize();
    controller.addListener(_onCameraValue);
    if (_isMeasuring) _watch.start();
  }

  @override
  void setMeasuring({required bool isOn}) {
    if (_isMeasuring == isOn || _disposed) return;
    _isMeasuring = isOn;
    if (!isOn) {
      _watch.stop();
    } else if (isInitialized && !_persistentFailureReported) {
      _watch.start();
    }
  }

  @override
  void keepPerson({required bool isOn}) => _poseBridge.keepsPerson = isOn;

  void _onCameraValue() {
    final String? error = _camera?.value.errorDescription;
    if (error != null) _reportFailure('The camera reported an error: $error');
  }

  void _reportFailure(String reason, [Object? error, StackTrace? stackTrace]) {
    if (_persistentFailureReported || _disposed) return;
    _persistentFailureReported = true;
    _watch.stop();
    _logger.error(reason, error, stackTrace);
    _onPersistentFailure?.call();
  }

  /// Guard for every await inside [initialize]: [dispose] can run mid-flight
  /// (State.dispose is synchronous and cannot wait for us), and once it has,
  /// any camera resources we create afterwards would leak.
  void _throwIfDisposedDuringInitialize() {
    if (_disposed) {
      throw const _DisposedDuringInitialize();
    }
  }

  @override
  Widget buildPreview() {
    final CameraController? camera = _camera;
    if (camera == null || !camera.value.isInitialized) {
      return const SizedBox.shrink();
    }
    return CameraPreview(camera);
  }

  @override
  Future<void> startRecording() => _recordingStart ??= _startRecording();

  Future<void> _startRecording() async {
    final CameraController camera = _requireCamera();
    _watch.start(limit: MotionFrameWatch.changeoverSeconds);
    try {
      if (camera.value.isStreamingImages) {
        await camera.stopImageStream();
      }
      await camera.startVideoRecording(
        onAvailable: _handleImage,
        enablePersistentRecording: false,
      );
    } on Object {
      if (!_disposed && !camera.value.isStreamingImages) {
        await camera.startImageStream(_handleImage);
      }
      rethrow;
    } finally {
      if (!_disposed && !_persistentFailureReported && _isMeasuring) {
        _watch.start();
      }
    }
  }

  @override
  Future<void> pauseRecording() => _requireCamera().pauseVideoRecording();

  @override
  Future<void> resumeRecording() => _requireCamera().resumeVideoRecording();

  @override
  Future<String> stopRecording() async {
    final CameraController camera = _requireCamera();
    final XFile file = await camera.stopVideoRecording();
    return file.path;
  }

  @override
  Future<void> cancelRecording() async {
    final CameraController? camera = _camera;
    if (camera?.value.isRecordingVideo != true) return;
    try {
      final XFile file = await camera!.stopVideoRecording();
      final File recording = File(file.path);
      if (await recording.exists()) {
        await recording.delete();
      }
    } on CameraException {
      // The camera already died (lifecycle race); there is nothing to
      // cancel and no recording file to clean up.
    }
  }

  @override
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    _clock.stop();
    _watch.stop();
    _camera?.removeListener(_onCameraValue);
    _onSample = null;
    _onPersistentFailure = null;
    try {
      await _initialization;
      await _recordingStart;
    } catch (_) {
      // Startup reports its own error; partially opened resources still close.
    }
    final CameraController? camera = _camera;
    _camera = null;
    try {
      if (camera?.value.isRecordingVideo == true) {
        final XFile file = await camera!.stopVideoRecording();
        final File recording = File(file.path);
        if (await recording.exists()) {
          await recording.delete();
        }
      } else if (camera?.value.isStreamingImages == true) {
        await camera!.stopImageStream();
      }
    } catch (_) {
      // The platform may already have released the camera during lifecycle exit.
    }
    try {
      await camera?.dispose();
    } finally {
      await _poseBridge.dispose();
    }
  }

  CameraController _requireCamera() {
    final CameraController? camera = _camera;
    if (camera == null || !camera.value.isInitialized) {
      throw StateError('Camera is not initialized');
    }
    return camera;
  }

  /// Whether a frame is wider than the upright picture it holds. The iOS
  /// plugin delivers upright frames and Android delivers sensor frames.
  bool _swapsDimensions(CameraDescription? description) =>
      !Platform.isIOS &&
      (description?.sensorOrientation ?? 0).abs() % 180 == 90;

  Future<void> _handleImage(CameraImage image) async {
    if (_processingFrame || _disposed || !_isMeasuring || _onSample == null) {
      return;
    }
    _processingFrame = true;
    final int timestampMs = _clock.elapsedMilliseconds;
    try {
      final CameraDescription description = _description!;
      final MotionPoseDetection detection = await _poseBridge.detect(
        image: image,
        sensorOrientation: description.sensorOrientation,
        isFrontCamera: description.lensDirection == CameraLensDirection.front,
        timestampMs: timestampMs,
      );
      _consecutiveDetectionFailures = 0;
      _watch.onFrame();
      if (!_disposed && _isMeasuring) {
        final bool swapsDimensions = _swapsDimensions(description);
        _onSample?.call(
          MotionPoseSample(
            detection: detection,
            frameWidth: swapsDimensions ? image.height : image.width,
            frameHeight: swapsDimensions ? image.width : image.height,
          ),
        );
      }
    } on Object catch (error, stackTrace) {
      _consecutiveDetectionFailures += 1;
      _watch.onFrame();
      if (_consecutiveDetectionFailures == 1) {
        _logger.warning('Motion pose detection failed', error, stackTrace);
      }
      if (_consecutiveDetectionFailures >= persistentFailureThreshold) {
        _reportFailure(
          'Motion pose detection failed '
          '$_consecutiveDetectionFailures frames in a row',
          error,
          stackTrace,
        );
      }
      if (!_disposed && _isMeasuring) {
        final bool swapsDimensions = _swapsDimensions(_description);
        _onSample?.call(
          MotionPoseSample(
            detection: MotionPoseDetection.empty(timestampMs: timestampMs),
            frameWidth: swapsDimensions ? image.height : image.width,
            frameHeight: swapsDimensions ? image.width : image.height,
          ),
        );
      }
    } finally {
      _processingFrame = false;
    }
  }
}
