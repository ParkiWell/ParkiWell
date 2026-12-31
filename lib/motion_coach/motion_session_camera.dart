import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart' show CameraException;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../services/app_logger.dart';
import 'motion_capture_driver.dart';

/// What a person can do about a [MotionProblem].
enum MotionRemedy {
  /// Opening the camera again can work.
  tryAgain,

  /// The camera can be allowed when the device asks for it again.
  tryAgainOrSettings,

  /// Only the settings of the device can solve it.
  settings,

  /// Nothing on this device solves it.
  none,
}

/// Why a session cannot run right now, in words for the person.
@immutable
class MotionProblem {
  const MotionProblem(
    this.title,
    this.body, {
    this.remedy = MotionRemedy.tryAgain,
  });

  /// What to say when [MotionSessionCamera.open] throws [error].
  ///
  /// The camera plugin has no error code for a camera that another app is
  /// using, so the message for an unknown failure names no cause.
  factory MotionProblem.fromCamera(Object error) {
    if (error is! CameraException) {
      return const MotionProblem(
        "Couldn't start movement tracking",
        "Motion Coach couldn't get ready to follow your movements. Try again. "
            "If that doesn't help, close and reopen ParkiWell.",
      );
    }
    return switch (error.code) {
      // Android shows its request again after one refusal. iOS never does.
      'CameraAccessDenied'
          when defaultTargetPlatform == TargetPlatform.android =>
        const MotionProblem(
          'Camera access is needed',
          'Motion Coach uses the camera to count repetitions. Try again and '
              "allow access. If you don't see a request, allow camera access "
              'for ParkiWell in your device settings.',
          remedy: MotionRemedy.tryAgainOrSettings,
        ),
      'CameraAccessDenied' ||
      'CameraAccessDeniedWithoutPrompt' => const MotionProblem(
        'Camera access is turned off',
        'Motion Coach uses the camera to count repetitions. Allow camera '
            'access for ParkiWell in your device settings, then return here.',
        remedy: MotionRemedy.settings,
      ),
      'CameraAccessRestricted' => const MotionProblem(
        'Camera access is restricted',
        'A restriction on this device, such as Screen Time, blocks the '
            'camera. Change it in your device settings, or ask the person who '
            'manages the device.',
        remedy: MotionRemedy.settings,
      ),
      'NoCamera' => const MotionProblem(
        'No front camera found',
        "Motion Coach needs a front camera, and this device doesn't have one "
            'that ParkiWell can use. You can still view each exercise and its '
            'instructions.',
        remedy: MotionRemedy.none,
      ),
      _ => const MotionProblem(
        "Couldn't start the camera",
        "The camera didn't respond. Try again. If that doesn't help, close "
            'and reopen ParkiWell.',
      ),
    };
  }

  /// Pose detection failed continuously, or frames stopped arriving, while
  /// the camera was running.
  static const MotionProblem trackingStopped = MotionProblem(
    'Movement tracking stopped',
    "Motion Coach can't follow your movements right now. Try again to restart "
        'the camera.',
  );

  static const MotionProblem turnedOff = MotionProblem(
    'Motion Coach is unavailable',
    'Camera sessions are temporarily turned off. You can still view each '
        'exercise and its instructions.',
    remedy: MotionRemedy.none,
  );

  final String title;
  final String body;
  final MotionRemedy remedy;

  /// True when a visit to the settings can solve it.
  bool get offersSettings =>
      remedy == MotionRemedy.settings ||
      remedy == MotionRemedy.tryAgainOrSettings;
}

/// The camera of one session and the recording it may be making.
///
/// A recording covers the whole session or does not exist. A file that is
/// missing movements would contradict the count the person saw, so turning
/// the camera off deletes it and the session goes on without one.
class MotionSessionCamera {
  MotionSessionCamera({
    required this.createDriver,
    required bool wantsRecording,
  }) : _mayRecord = wantsRecording;

  /// How long to wait for the camera. One that stopped answering may never do
  /// what it was told, and neither the results nor the way out can wait for it.
  static const Duration _limit = Duration(seconds: 4);

  /// The same for the start and the end of a recording, which take longer.
  static const Duration _fileLimit = Duration(seconds: 8);

  final MotionCaptureDriverFactory createDriver;
  final AppLogger _logger = AppLogger();
  MotionCaptureDriver? _driver;
  Future<void>? _cleanup;
  bool _mayRecord;
  bool _recording = false;
  bool _held = false;
  Future<bool>? _holding;

  /// Changes whenever the camera is turned off. An [open] that is still
  /// waiting for the previous camera can then tell that nobody wants it.
  int _turnedOff = 0;

  /// The driver while it has a picture to show.
  MotionCaptureDriver? get live =>
      _driver?.isInitialized ?? false ? _driver : null;
  bool get isOn => _driver != null;

  /// See [MotionCaptureDriver.setMeasuring]. A camera that opens later
  /// measures again.
  void setMeasuring({required bool isOn}) => _driver?.setMeasuring(isOn: isOn);

  /// See [MotionCaptureDriver.keepPerson].
  void keepPerson({required bool isOn}) => _driver?.keepPerson(isOn: isOn);
  bool get isRecording => _recording;

  /// Opens a fresh camera. Throws when it cannot start, and then leaves
  /// nothing open. Opens nothing when the camera is turned off meanwhile.
  Future<void> open(
    MotionSampleCallback onSample, {
    required VoidCallback onPersistentFailure,
  }) async {
    final Future<void> previous = turnOff();
    final int request = _turnedOff;
    await previous;
    if (request != _turnedOff) return;
    final MotionCaptureDriver driver = createDriver();
    _driver = driver;
    try {
      await driver.initialize(
        onSample,
        onPersistentFailure: onPersistentFailure,
      );
    } on Object {
      if (_driver == driver) await turnOff();
      rethrow;
    }
  }

  /// Starts the recording, or goes on with one that was held.
  ///
  /// Returns false when a held recording cannot go on or the camera does not
  /// answer. The camera has to be opened again then. A recording that cannot
  /// start at all is no failure, because the session is coached either way.
  Future<bool> record() async {
    await _holding;
    final MotionCaptureDriver? driver = _driver;
    if (driver == null || !_mayRecord) return true;
    if (_recording) {
      if (!_held) return true;
      try {
        await driver.resumeRecording().timeout(_limit);
        _held = false;
        return true;
      } on Object catch (error, stackTrace) {
        _logger.warning('Recording could not go on', error, stackTrace);
        return false;
      }
    }
    try {
      await driver.startRecording().timeout(_fileLimit);
      if (_driver == driver) _recording = true;
    } on Object catch (error, stackTrace) {
      _mayRecord = false;
      _logger.warning('Recording could not start', error, stackTrace);
      // A start that is only late would record behind a session without a
      // recording.
      return error is! TimeoutException;
    }
    return true;
  }

  /// Holds the recording while the camera stays on. Returns false when there
  /// is no recording or the phone cannot hold it.
  Future<bool> hold() => _holding = _hold();

  Future<bool> _hold() async {
    final MotionCaptureDriver? driver = _driver;
    if (driver == null || !_recording) return false;
    if (_held) return true;
    try {
      await driver.pauseRecording().timeout(_limit);
      _held = true;
      return true;
    } on Object catch (error, stackTrace) {
      _logger.warning('Recording could not be held', error, stackTrace);
      return false;
    }
  }

  /// Ends the recording, turns the camera off, and returns the file, or an
  /// empty path when there is none. The recording first goes on for [tail].
  ///
  /// The driver is claimed before the first wait, so [turnOff] can neither
  /// stop nor delete the recording being closed.
  Future<String> finish({Duration tail = Duration.zero}) async {
    _turnedOff += 1;
    final MotionCaptureDriver? driver = _driver;
    _driver = null;
    String path = '';
    if (driver == null) return path;
    if (_recording) {
      _recording = false;
      if (tail > Duration.zero) await Future<void>.delayed(tail);
      final Future<String> stopped = driver.stopRecording();
      try {
        path = await stopped.timeout(_fileLimit);
      } on TimeoutException catch (error, stackTrace) {
        _logger.warning('Recording took too long to save', error, stackTrace);
        // Nobody asks for a file that arrives after this.
        unawaited(stopped.then(deleteRecording, onError: (Object _) {}));
      } on Object catch (error, stackTrace) {
        _logger.warning('Recording could not be saved', error, stackTrace);
      }
    }
    await _dispose(driver);
    return path;
  }

  /// Turns the camera off and deletes an unfinished recording.
  Future<void> turnOff() {
    _turnedOff += 1;
    if (_recording) {
      _recording = false;
      _held = false;
      _mayRecord = false;
    }
    final MotionCaptureDriver? driver = _driver;
    _driver = null;
    if (driver == null) return _cleanup ?? Future<void>.value();
    return _cleanup = _dispose(driver);
  }

  /// Closes [driver], and stops waiting for it after [_limit].
  Future<void> _dispose(MotionCaptureDriver driver) =>
      _close(driver).timeout(_limit, onTimeout: () {});

  Future<void> _close(MotionCaptureDriver driver) async {
    try {
      if (driver.isRecording) await driver.cancelRecording();
    } on Object catch (error, stackTrace) {
      _logger.warning('Recording was not cancelled', error, stackTrace);
    }
    try {
      await driver.dispose();
    } on Object catch (error, stackTrace) {
      _logger.warning('Motion camera cleanup failed', error, stackTrace);
    }
  }

  static Future<void> deleteRecording(String path) async {
    if (path.isEmpty) return;
    try {
      final File file = File(path);
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (error, stackTrace) {
      AppLogger().warning('Recording was not deleted', error, stackTrace);
    }
  }
}

/// How long the camera stays on without a use for it, such as during a pause.
const Duration motionCameraIdleLimit = Duration(minutes: 2);

/// Calls [onReached] when nobody has been in view for [motionCameraIdleLimit].
class MotionAbsenceLimit {
  MotionAbsenceLimit(this.onReached);

  final VoidCallback onReached;
  Timer? _timer;

  /// Whether the camera waits for someone and sees nobody. The time runs from
  /// the first true value after a false one.
  set isAlone(bool isAlone) {
    if (!isAlone) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer(motionCameraIdleLimit, onReached);
  }
}

/// Tells a page with a camera when another page covers it.
///
/// A link from an email can open the account page at any moment. The camera
/// must not film or count someone who cannot see the page that uses it.
mixin CameraPage<T extends StatefulWidget> on State<T> {
  bool _isCovered = false;

  /// Whether this page is the one that the person sees.
  bool get isInFront => ModalRoute.of(context)?.isCurrent ?? true;

  /// Called after another page or a question has opened over this one, and
  /// again after it has closed.
  void onCoverChanged({required bool isCovered});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ModalRoute<Object?>? route = ModalRoute.of(context);
    // A page that is closing is not in front either, and it needs no answer.
    final bool isCovered = route != null && route.isActive && !route.isCurrent;
    if (isCovered == _isCovered) return;
    _isCovered = isCovered;
    // The answer changes what is on the screen, which a build does not allow.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && isCovered == _isCovered) {
        onCoverChanged(isCovered: isCovered);
      }
    });
  }
}
