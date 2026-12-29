import 'dart:io';

import 'package:camera/camera.dart' show CameraException;
import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import 'motion_capture_driver.dart';

/// Why a session cannot run right now, in words for the person.
@immutable
class MotionProblem {
  const MotionProblem(this.title, this.body, {this.needsPermission = false});

  /// What to say when [MotionSessionCamera.open] throws [error].
  factory MotionProblem.fromCamera(Object error) {
    if (error is! CameraException) {
      return const MotionProblem(
        'The coach could not start',
        'The motion model on this phone could not be prepared. Restart '
            'ParkiWell and try again.',
      );
    }
    return switch (error.code) {
      'CameraAccessDenied' ||
      'CameraAccessDeniedWithoutPrompt' ||
      'CameraAccessRestricted' => const MotionProblem(
        'Camera access is needed',
        'Allow Camera access for ParkiWell in your phone settings, then come '
            'back here.',
        needsPermission: true,
      ),
      'NoCamera' => const MotionProblem(
        'Camera could not start',
        'Motion coach needs a front camera. Try a phone or tablet that has '
            'one.',
      ),
      _ => const MotionProblem(
        'Camera could not start',
        'Close other apps using the camera, then try again.',
      ),
    };
  }

  static const MotionProblem turnedOff = MotionProblem(
    'Motion coach is unavailable',
    'Camera coaching is currently turned off.',
  );

  final String title;
  final String body;

  /// True when only the phone's settings can solve it.
  final bool needsPermission;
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

  final MotionCaptureDriverFactory createDriver;
  final AppLogger _logger = AppLogger();
  MotionCaptureDriver? _driver;
  Future<void>? _cleanup;
  bool _mayRecord;
  bool _recording = false;
  bool _held = false;

  /// The driver while it has a picture to show.
  MotionCaptureDriver? get live =>
      _driver?.isInitialized ?? false ? _driver : null;
  bool get isOn => _driver != null;
  bool get isRecording => _recording;

  /// Opens a fresh camera. Throws when it cannot start, and then leaves
  /// nothing open.
  Future<void> open(
    MotionSampleCallback onSample, {
    required VoidCallback onPersistentFailure,
  }) async {
    await turnOff();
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
  /// Returns false when a held recording cannot go on. The camera has to be
  /// opened again then. A recording that cannot start at all is no failure,
  /// because the session is coached either way.
  Future<bool> record() async {
    final MotionCaptureDriver? driver = _driver;
    if (driver == null || !_mayRecord) return true;
    if (_recording) {
      if (!_held) return true;
      try {
        await driver.resumeRecording();
        _held = false;
        return true;
      } on Object catch (error, stackTrace) {
        _logger.warning('Recording could not go on', error, stackTrace);
        return false;
      }
    }
    try {
      await driver.startRecording();
      if (_driver == driver) _recording = true;
    } on Object catch (error, stackTrace) {
      _mayRecord = false;
      _logger.warning('Recording could not start', error, stackTrace);
    }
    return true;
  }

  /// Holds the recording while the camera stays on. Returns false when there
  /// is no recording or the phone cannot hold it.
  Future<bool> hold() async {
    final MotionCaptureDriver? driver = _driver;
    if (driver == null || !_recording) return false;
    if (_held) return true;
    try {
      await driver.pauseRecording();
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
    final MotionCaptureDriver? driver = _driver;
    _driver = null;
    String path = '';
    if (driver == null) return path;
    if (_recording) {
      _recording = false;
      if (tail > Duration.zero) await Future<void>.delayed(tail);
      try {
        path = await driver.stopRecording();
      } on Object catch (error, stackTrace) {
        _logger.warning('Recording could not be saved', error, stackTrace);
      }
    }
    await _dispose(driver);
    return path;
  }

  /// Turns the camera off and deletes an unfinished recording.
  Future<void> turnOff() {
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

  Future<void> _dispose(MotionCaptureDriver driver) async {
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
