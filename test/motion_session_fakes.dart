import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart' show RecordingBreak;
import 'package:parkiwell/motion_coach/motion_capture_driver.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_cue_speaker.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';
import 'package:parkiwell/theme/app_theme.dart';

import 'motion_pose_fixtures.dart';

/// A camera that delivers the samples a test emits.
class FakeCaptureDriver implements MotionCaptureDriver {
  FakeCaptureDriver({this.initializeError, this.recordingError});

  final Object? initializeError;

  /// Thrown by [startRecording], as on a phone with no storage left.
  final Object? recordingError;

  static const String videoPath = '/tmp/parkiwell-motion-test.mp4';

  MotionSampleCallback? _onSample;
  VoidCallback? reportPersistentFailure;
  bool _initialized = false;
  bool _recording = false;
  bool canHold = true;
  int startCalls = 0;
  int holdCalls = 0;
  int resumeCalls = 0;
  int stopCalls = 0;
  int cancelCalls = 0;
  int disposeCalls = 0;

  /// Set to make [stopRecording] wait until it completes.
  Completer<void>? stopGate;

  /// The same for [initialize], [startRecording], [pauseRecording], and
  /// [dispose].
  Completer<void>? initializeGate;
  Completer<void>? startGate;
  Completer<void>? holdGate;
  Completer<void>? disposeGate;

  /// Whether camera frames reach the pose model.
  bool isMeasuring = true;

  /// Delivers one frame, which is dropped while nothing is measured.
  void emit(MotionPoseSample sample) {
    if (isMeasuring) _onSample?.call(sample);
  }

  @override
  void setMeasuring({required bool isOn}) => isMeasuring = isOn;

  /// Whether only the person followed so far is measured.
  bool keepsPerson = false;

  @override
  void keepPerson({required bool isOn}) => keepsPerson = isOn;

  @override
  bool get isInitialized => _initialized;

  @override
  bool get isRecording => _recording;

  @override
  double get aspectRatio => 4 / 3;

  @override
  Widget buildPreview() => const ColoredBox(color: Colors.black);

  @override
  Future<void> initialize(
    MotionSampleCallback onSample, {
    VoidCallback? onPersistentFailure,
  }) async {
    if (initializeError case final Object error) throw error;
    await initializeGate?.future;
    _onSample = onSample;
    reportPersistentFailure = onPersistentFailure;
    _initialized = true;
  }

  @override
  Future<void> startRecording() async {
    startCalls += 1;
    if (recordingError case final Object error) throw error;
    await startGate?.future;
    _recording = true;
  }

  @override
  Future<void> pauseRecording() async {
    holdCalls += 1;
    await holdGate?.future;
    if (!canHold) throw UnsupportedError('This phone cannot hold a recording');
  }

  @override
  Future<void> resumeRecording() async => resumeCalls += 1;

  @override
  Future<String> stopRecording() async {
    stopCalls += 1;
    await stopGate?.future;
    _recording = false;
    return videoPath;
  }

  @override
  Future<void> cancelRecording() async {
    if (_recording) cancelCalls += 1;
    _recording = false;
  }

  @override
  Future<void> dispose() async {
    disposeCalls += 1;
    await disposeGate?.future;
    _initialized = false;
    _onSample = null;
  }
}

class FakeCueSpeaker implements MotionCueSpeaker {
  final List<String> spoken = <String>[];
  bool disposed = false;

  /// How long every sentence lasts.
  Duration length = Duration.zero;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> speak(String text) async {
    spoken.add(text);
    if (length > Duration.zero) await Future<void>.delayed(length);
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async => disposed = true;
}

/// What the session handed to the report, once per call.
class ReportCalls {
  final List<
    ({
      String videoPath,
      MotionVideoSource source,
      bool replaceRoute,
      List<MotionPoseSample> samples,
      List<RecordingBreak> breaks,
      MotionSessionRecord? count,
    })
  >
  all = [];

  Future<void> open(
    BuildContext context, {
    required MotionExerciseDefinition exercise,
    required String videoPath,
    required MotionVideoSource source,
    bool replaceRoute = false,
    List<MotionPoseSample>? liveSamples,
    List<RecordingBreak> breaks = const <RecordingBreak>[],
    MotionSessionRecord? count,
    MotionReferenceLibrary? library,
    MotionSessionHistory? history,
  }) async {
    all.add((
      videoPath: videoPath,
      source: source,
      replaceRoute: replaceRoute,
      samples: liveSamples!,
      breaks: breaks,
      count: count,
    ));
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const Text('Report')),
    );
  }
}

/// Feeds a session with arm raises on one running clock.
class ArmRaises {
  ArmRaises(this.driver);

  FakeCaptureDriver driver;
  int timestampMs = 0;

  void _emit(
    double angle,
    int stepMs, {
    bool wellFramed = true,
    int people = 1,
  }) {
    driver.emit(
      armRaiseSample(
        angle,
        timestampMs,
        wellFramed: wellFramed,
        people: people,
      ),
    );
    timestampMs += stepMs;
  }

  /// Stand still in view for [frames] frames.
  void wait(int frames, {bool wellFramed = true, int people = 1}) {
    for (int index = 0; index < frames; index += 1) {
      _emit(10, 60, wellFramed: wellFramed, people: people);
    }
  }

  /// Stay in place until the coach counts the person as in position.
  void settle() => wait(50);

  /// Raises one hand for a second and lowers it again.
  void raiseHand() {
    wait(12);
    for (int index = 0; index < 17; index += 1) {
      driver.emit(raisedHandSample(timestampMs));
      timestampMs += 60;
    }
    wait(6);
  }

  /// One movement up to [size] degrees above rest and back. The engine asks
  /// for a slower movement when a small one takes under 400 ms per sample.
  void raise({double size = 60, int stepMs = 300}) {
    for (final double phase in repPhase) {
      _emit(10 + size * phase, stepMs);
    }
  }

  /// One frame at [angle].
  void hold(double angle, int stepMs) => _emit(angle, stepMs);

  /// Move from rest up to [angle].
  void lift(double angle) {
    for (int index = 1; index <= 6; index += 1) {
      _emit(10 + (angle - 10) * index / 6, 200);
    }
  }
}

Future<void> pumpSession(WidgetTester tester, Widget session) =>
    tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme(), home: session));

/// Gets into position, raises one hand, and waits for the end of the countdown.
Future<void> startByHand(WidgetTester tester, ArmRaises body) async {
  body.settle();
  await tester.pump();
  body.raiseHand();
  await tester.pump();
  await countDown(tester);
}

/// Lets the five seconds before an exercise pass.
Future<void> countDown(WidgetTester tester) async {
  for (int second = 0; second < 5; second += 1) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pump();
  await tester.pump();
}
