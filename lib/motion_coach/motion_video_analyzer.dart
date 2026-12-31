import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:motion_engine/motion_engine.dart';

import 'motion_coach_session.dart';
import 'motion_pose_bridge.dart';

/// Where a video came from, which decides whether its pixels are mirrored.
enum MotionVideoSource {
  /// Recorded by the motion coach with the front camera. The iOS camera
  /// plugin writes mirrored pixels to the file and Android does not.
  inAppFrontCamera,

  /// Any other video. Files carry no reliable sign of mirrored pixels, so
  /// these are read as unmirrored.
  other,
}

enum MotionVideoFailure {
  unreadableFile("Couldn't open this video. Choose another video."),
  noVideoTrack('This file has no video. Choose another file.'),
  tooShort('This video is too short. Choose one that is at least 3 seconds.'),
  noPersonFound(
    'No person was found in the video. Choose one that shows your whole body '
    'in good light.',
  ),
  cancelled('The video analysis was canceled.'),
  modelFailed('The video analysis did not finish. Try again.');

  const MotionVideoFailure(this.message);

  /// Text that can be shown to the user.
  final String message;
}

class MotionVideoAnalysisException implements Exception {
  const MotionVideoAnalysisException(this.failure, {this.details});

  final MotionVideoFailure failure;

  /// Platform diagnostics for logs.
  final String? details;

  String get message => failure.message;

  @override
  String toString() =>
      'MotionVideoAnalysisException(${failure.name}): ${details ?? message}';
}

sealed class MotionVideoAnalysisEvent {
  const MotionVideoAnalysisEvent();
}

class MotionVideoAnalysisProgress extends MotionVideoAnalysisEvent {
  const MotionVideoAnalysisProgress(this.fraction);

  /// From 0 to 1, never decreasing.
  final double fraction;
}

class MotionVideoAnalysisCompleted extends MotionVideoAnalysisEvent {
  const MotionVideoAnalysisCompleted(this.analysis);

  final MotionVideoAnalysis analysis;
}

/// Pose samples measured from a video file.
class MotionVideoAnalysis {
  const MotionVideoAnalysis({
    required this.samples,
    required this.width,
    required this.height,
    required this.duration,
    required this.sourceDuration,
    required this.trimmed,
    required this.otherPeopleVisible,
  });

  /// One sample per analysed frame, timestamped in playback time. Side labels
  /// are anatomical, and image coordinates match the displayed video.
  final List<MotionPoseSample> samples;

  /// Size of the video as displayed, after its rotation is applied.
  final int width;
  final int height;

  /// Length of the analysed part.
  final Duration duration;
  final Duration sourceDuration;

  /// Whether only the first part of a long video was analysed.
  final bool trimmed;

  /// Whether someone besides the main person was in shot for a while.
  final bool otherPeopleVisible;

  double get effectiveFps {
    if (samples.length < 2) return 0;
    final int spanMs =
        samples.last.detection.timestampMs -
        samples.first.detection.timestampMs;
    return spanMs <= 0 ? 0 : (samples.length - 1) * 1000 / spanMs;
  }

  /// Fraction of frames where the main person was found.
  double get personCoverage => samples.isEmpty
      ? 0
      : samples.where((s) => s.detection.hasCompletePose).length /
            samples.length;

  /// Engine frames for [spec], with the framing rules the live check uses.
  List<PoseFrame> framesFor(ExerciseSpec spec) {
    final List<int> landmarks = framingLandmarksFor(spec);
    return <PoseFrame>[
      for (final MotionPoseSample sample in samples)
        poseFrameFromDetection(
          sample.detection,
          inFrame:
              assessFraming(sample.detection, additionalLandmarks: landmarks) ==
              MotionFramingStatus.ready,
        ),
    ];
  }

  /// The most common framing status for [spec] among unusable frames, or
  /// null when at least [requiredCoverage] of the frames are usable.
  MotionFramingStatus? framingProblemFor(
    ExerciseSpec spec, {
    double requiredCoverage = 0.8,
  }) {
    final List<int> landmarks = framingLandmarksFor(spec);
    final Map<MotionFramingStatus, int> counts = <MotionFramingStatus, int>{};
    for (final MotionPoseSample sample in samples) {
      counts.update(
        assessFraming(sample.detection, additionalLandmarks: landmarks),
        (int count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    final int ready = counts.remove(MotionFramingStatus.ready) ?? 0;
    if (counts.isEmpty || ready >= samples.length * requiredCoverage) {
      return null;
    }
    return _mostCommon(counts);
  }

  /// The part of the body that [spec] needs and that was out of view or unclear
  /// most often, or null when none was.
  MotionBodyPart? hiddenPartFor(ExerciseSpec spec) {
    final List<int> landmarks = framingLandmarksFor(spec);
    final Map<MotionBodyPart, int> counts = <MotionBodyPart, int>{};
    for (final MotionPoseSample sample in samples) {
      final MotionBodyPart? hidden = hiddenBodyPart(
        sample.detection,
        additionalLandmarks: landmarks,
      );
      if (hidden != null) {
        counts.update(hidden, (int count) => count + 1, ifAbsent: () => 1);
      }
    }
    return counts.isEmpty ? null : _mostCommon(counts);
  }

  static T _mostCommon<T extends Object>(Map<T, int> counts) =>
      counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
}

/// Runs a video file through the pose model on this device.
class MotionVideoAnalyzer {
  MotionVideoAnalyzer({
    MethodChannel channel = motionPoseChannel,
    Future<String> Function() modelPath = ensureMotionPoseModelFile,
  }) : _channel = channel,
       _modelPath = modelPath;

  static const Duration maximumDuration = Duration(minutes: 3);

  /// Lowest analysed rate for sources that can supply it. The native side
  /// keeps every Nth source frame so that frame spacing stays even, which
  /// means a 30 fps video is analysed at 30 fps.
  static const int targetFps = 20;

  static int _nextId = 0;

  final MethodChannel _channel;
  final Future<String> Function() _modelPath;
  _VideoRun? _active;

  /// Analyse the video at [path], a file path or an Android `content://` URI.
  ///
  /// The single-subscription stream reports progress, then one
  /// [MotionVideoAnalysisCompleted], then closes. Failures arrive as a
  /// [MotionVideoAnalysisException] error. Cancelling the subscription stops
  /// the native work. Starting another analysis fails the earlier stream with
  /// [MotionVideoFailure.cancelled].
  Stream<MotionVideoAnalysisEvent> analyze(
    String path, {
    MotionVideoSource source = MotionVideoSource.other,
  }) {
    _active?.cancel();
    final _VideoRun run = _VideoRun(
      channel: _channel,
      modelPath: _modelPath,
      path: path,
      id: 'video-${_nextId++}',
      mirroredPixels:
          source == MotionVideoSource.inAppFrontCamera &&
          defaultTargetPlatform == TargetPlatform.iOS,
    );
    _active = run;
    return run.stream;
  }

  /// Stop the current analysis, if any.
  void cancel() {
    _active?.cancel();
    _active = null;
  }
}

class _VideoRun {
  _VideoRun({
    required this.channel,
    required this.modelPath,
    required this.path,
    required this.id,
    required this.mirroredPixels,
  }) {
    _controller = StreamController<MotionVideoAnalysisEvent>(
      onListen: _run,
      onCancel: cancel,
    );
  }

  final MethodChannel channel;
  final Future<String> Function() modelPath;
  final String path;
  final String id;
  final bool mirroredPixels;
  late final StreamController<MotionVideoAnalysisEvent> _controller;
  bool _started = false;
  bool _finished = false;
  double _progress = 0;

  Stream<MotionVideoAnalysisEvent> get stream => _controller.stream;

  void cancel() {
    if (_finished) return;
    if (_started) unawaited(_cancelNative());
    _fail(const MotionVideoAnalysisException(MotionVideoFailure.cancelled));
  }

  Future<void> _cancelNative() async {
    try {
      await channel.invokeMethod<void>('cancelVideoAnalysis', <String, Object?>{
        'analysisId': id,
      });
    } on Object {
      // The engine is shutting down, which releases the native job as well.
    }
  }

  void _fail(MotionVideoAnalysisException error) {
    if (_finished) return;
    _finished = true;
    if (_controller.hasListener) _controller.addError(error);
    unawaited(_controller.close());
  }

  Future<void> _run() async {
    if (_finished) return;
    try {
      final String model = await modelPath();
      if (_finished) return;
      _started = true;

      final _Pass? single = await _analyzePass(model, people: 1);
      if (_finished) return;
      final _Pass? pass = single ?? await _analyzePass(model, people: 2);
      if (_finished || pass == null) return;
      final _VideoInfo video = pass.video;

      final List<MotionPoseDetection> person = pass.person;
      final int found = person.where((d) => d.hasCompletePose).length;
      // A few stray detections in a video without people are model noise.
      if (found == 0 || found < person.length * 0.05) {
        throw const MotionVideoAnalysisException(
          MotionVideoFailure.noPersonFound,
        );
      }
      final MotionVideoAnalysis analysis = MotionVideoAnalysis(
        samples: <MotionPoseSample>[
          for (final MotionPoseDetection detection in person)
            MotionPoseSample(
              detection: _normalized(detection, video.displayedMirrored),
              frameWidth: video.width,
              frameHeight: video.height,
            ),
        ],
        width: video.width,
        height: video.height,
        duration: video.analyzedDuration,
        sourceDuration: video.duration,
        trimmed: video.trimmed,
        otherPeopleVisible: pass.otherPeopleVisible,
      );
      _controller.add(const MotionVideoAnalysisProgress(1));
      if (_finished) return;
      _finished = true;
      _controller.add(MotionVideoAnalysisCompleted(analysis));
      await _controller.close();
    } on MotionVideoAnalysisException catch (error) {
      _fail(error);
    } on PlatformException catch (error) {
      _fail(
        MotionVideoAnalysisException(
          _failureFor(error.code),
          details: '${error.code}: ${error.message}',
        ),
      );
    } on Object catch (error) {
      _fail(
        MotionVideoAnalysisException(
          MotionVideoFailure.modelFailed,
          details: '$error',
        ),
      );
      if (_started) await _cancelNative();
    }
  }

  /// Read the whole video once, tracking [people] people.
  ///
  /// With one person this returns null as soon as the periodic checks show
  /// that the tracked person is not the main person in the video.
  Future<_Pass?> _analyzePass(String model, {required int people}) async {
    final _VideoInfo video = _VideoInfo.fromMap(
      await _invoke('startVideoAnalysis', <String, Object?>{
        'path': path,
        'modelPath': model,
        'targetFps': MotionVideoAnalyzer.targetFps,
        'maxDurationMs': MotionVideoAnalyzer.maximumDuration.inMilliseconds,
        'people': people,
      }),
    );
    if (_finished) return null;

    final double aspectRatio = video.width / video.height;
    final List<MotionPoseDetection> tracked = <MotionPoseDetection>[];
    final List<MotionPoseDetection> trackedAtChecks = <MotionPoseDetection>[];
    // Holds the checks when one person is tracked, and every frame otherwise.
    final MotionPersonTracker tracker = MotionPersonTracker(
      aspectRatio: aspectRatio,
    );

    bool followsSomeoneElse() {
      final List<MotionPoseDetection> main = tracker.mainPerson();
      int different = 0;
      for (int i = 0; i < main.length; i += 1) {
        final MotionTorsoBox? expected = MotionTorsoBox.of(
          main[i],
          aspectRatio: aspectRatio,
        );
        final MotionTorsoBox? actual = MotionTorsoBox.of(
          trackedAtChecks[i],
          aspectRatio: aspectRatio,
        );
        if (expected != null &&
            actual != null &&
            expected.differenceFrom(actual) >
                MotionTorsoBox.toleranceAfter(0)) {
          different += 1;
        }
      }
      return different >= 2;
    }

    bool done = false;
    while (!done) {
      final Map<Object?, Object?> chunk = await _invoke(
        'nextVideoAnalysisChunk',
      );
      if (_finished) return null;
      bool checked = false;
      for (final Object? frame in chunk['frames']! as List<Object?>) {
        final Map<Object?, Object?> raw = frame! as Map<Object?, Object?>;
        final int timestampMs = (raw['timestampMs']! as num).toInt();
        final List<MotionPoseDetection> candidates =
            MotionPoseDetection.candidatesFromMap(raw);
        if (people > 1) {
          tracker.add(timestampMs, candidates);
          continue;
        }
        tracked.add(
          candidates.firstOrNull ??
              MotionPoseDetection.empty(timestampMs: timestampMs),
        );
        if (raw['check'] case final Map<Object?, Object?> check) {
          tracker.add(
            timestampMs,
            MotionPoseDetection.candidatesFromMap(check),
          );
          trackedAtChecks.add(tracked.last);
          checked = true;
        }
      }
      if (checked && followsSomeoneElse()) return null;
      done = chunk['done']! as bool;
      // The last step belongs to the result, which can still ask for a
      // second pass.
      _reportProgress((chunk['progress']! as num).toDouble() * 0.99);
    }
    return _Pass(
      video: video,
      person: people > 1 ? tracker.mainPerson() : tracked,
      otherPeopleVisible:
          tracker.framesWithOtherPeople >= 2 &&
          tracker.framesWithOtherPeople >= tracker.frameCount * 0.05,
    );
  }

  void _reportProgress(double fraction) {
    if (fraction <= _progress) return;
    _progress = math.min(fraction, 1);
    _controller.add(MotionVideoAnalysisProgress(_progress));
  }

  /// Detection runs on the stored pixels. A mirroring display transform moves
  /// the image coordinates, and mirrored pixels swap the side labels.
  MotionPoseDetection _normalized(
    MotionPoseDetection detection,
    bool displayedMirrored,
  ) {
    final MotionPoseDetection sided = mirroredPixels
        ? detection.withSidesSwapped(flipImageX: false)
        : detection;
    return displayedMirrored ? sided.withImageXFlipped() : sided;
  }

  Future<Map<Object?, Object?>> _invoke(
    String method, [
    Map<String, Object?> arguments = const <String, Object?>{},
  ]) async => (await channel.invokeMapMethod<Object?, Object?>(
    method,
    <String, Object?>{...arguments, 'analysisId': id},
  ))!;

  static MotionVideoFailure _failureFor(String code) => switch (code) {
    'UNREADABLE_FILE' => MotionVideoFailure.unreadableFile,
    'NO_VIDEO_TRACK' => MotionVideoFailure.noVideoTrack,
    'TOO_SHORT' => MotionVideoFailure.tooShort,
    'CANCELLED' => MotionVideoFailure.cancelled,
    _ => MotionVideoFailure.modelFailed,
  };
}

class _Pass {
  const _Pass({
    required this.video,
    required this.person,
    required this.otherPeopleVisible,
  });

  final _VideoInfo video;

  /// The main person in every analysed frame, empty where they are missing.
  final List<MotionPoseDetection> person;
  final bool otherPeopleVisible;
}

class _VideoInfo {
  _VideoInfo.fromMap(Map<Object?, Object?> map)
    : width = (map['width']! as num).round(),
      height = (map['height']! as num).round(),
      duration = Duration(milliseconds: (map['durationMs']! as num).toInt()),
      analyzedDuration = Duration(
        milliseconds: (map['analyzedDurationMs']! as num).toInt(),
      ),
      trimmed = map['trimmed']! as bool,
      displayedMirrored = map['displayedMirrored']! as bool;

  final int width;
  final int height;
  final Duration duration;
  final Duration analyzedDuration;
  final bool trimmed;
  final bool displayedMirrored;
}

/// Groups detections into per-person tracks over a whole video and picks the
/// person who is largest and visible for longest.
///
/// Waiting for the whole video avoids locking onto a bystander who happens to
/// be the only person detected in the first frames.
class MotionPersonTracker {
  MotionPersonTracker({required this.aspectRatio});

  final double aspectRatio;
  final List<int> _timestamps = <int>[];
  final List<_PersonTrack> _tracks = <_PersonTrack>[];
  int _framesWithOtherPeople = 0;

  int get frameCount => _timestamps.length;
  int get framesWithOtherPeople => _framesWithOtherPeople;

  void add(int timestampMs, List<MotionPoseDetection> candidates) {
    final int frame = _timestamps.length;
    _timestamps.add(timestampMs);
    final List<(MotionPoseDetection, MotionTorsoBox)> people =
        MotionMainPersonLock.distinctPeople(
          candidates,
          aspectRatio: aspectRatio,
        );
    if (people.length > 1) _framesWithOtherPeople += 1;

    // Pair people with tracks, closest match first.
    final List<(double, _PersonTrack, int)> matches = [
      for (final _PersonTrack track in _tracks)
        for (int i = 0; i < people.length; i += 1)
          (people[i].$2.differenceFrom(track.lastBox), track, i),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final Set<int> assigned = <int>{};
    for (final (double difference, _PersonTrack track, int i) in matches) {
      final int gapMs = timestampMs - _timestamps[track.lastFrame];
      if (assigned.contains(i) ||
          track.lastFrame == frame ||
          difference > MotionTorsoBox.toleranceAfter(gapMs)) {
        continue;
      }
      assigned.add(i);
      track.add(frame, people[i].$1, people[i].$2);
    }
    for (int i = 0; i < people.length; i += 1) {
      if (assigned.contains(i)) continue;
      _tracks.add(_PersonTrack()..add(frame, people[i].$1, people[i].$2));
    }
  }

  /// One detection per added frame, empty where the main person is missing.
  List<MotionPoseDetection> mainPerson() {
    final Map<int, MotionPoseDetection> chosen = <int, MotionPoseDetection>{};
    if (_tracks.isNotEmpty) {
      final List<_PersonTrack> ranked = List<_PersonTrack>.of(_tracks)
        ..sort((a, b) => b.weight.compareTo(a.weight));
      final double mainSize = ranked.first.averageSize;
      chosen.addAll(ranked.first.detections);
      // Someone who walks out and returns elsewhere starts a second track.
      // Accept it when it never overlaps the main track and has the same size.
      for (final _PersonTrack track in ranked.skip(1)) {
        if (math.log(track.averageSize / mainSize).abs() < 0.3 &&
            !track.detections.keys.any(chosen.containsKey)) {
          chosen.addAll(track.detections);
        }
      }
    }
    return List<MotionPoseDetection>.generate(
      _timestamps.length,
      (int frame) =>
          chosen[frame] ??
          MotionPoseDetection.empty(timestampMs: _timestamps[frame]),
      growable: false,
    );
  }
}

class _PersonTrack {
  final Map<int, MotionPoseDetection> detections = <int, MotionPoseDetection>{};
  late MotionTorsoBox lastBox;
  int lastFrame = -1;
  double weight = 0;
  double _sizes = 0;

  double get averageSize => _sizes / detections.length;

  void add(int frame, MotionPoseDetection detection, MotionTorsoBox box) {
    detections[frame] = detection;
    lastBox = box;
    lastFrame = frame;
    weight += box.size * box.visibility;
    _sizes += box.size;
  }
}
