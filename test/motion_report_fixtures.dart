import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';
import 'package:parkiwell/motion_coach/motion_report_player.dart';
import 'package:parkiwell/motion_coach/motion_report_tools.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';

/// Real pose sequences of the instructor in the demonstration clips, so the
/// reports in these tests come from the engine.
final Map<String, Object?> _replays =
    (jsonDecode(
              utf8.decode(
                gzip.decode(
                  File(
                    'test/fixtures/motion-replays.v1.json.gz',
                  ).readAsBytesSync(),
                ),
              ),
            )
            as Map<String, Object?>)['exercises']!
        as Map<String, Object?>;

/// Pose samples of the instructor doing [exerciseId].
///
/// The fixture stores body coordinates only, so image positions are a
/// projection of them into a portrait picture. [scale] changes the size of
/// the movement at a time in milliseconds, where 1 leaves it alone. The pose
/// model was unsure of the instructor's hands in some clips, and
/// [clearView] raises that confidence above the app's framing limit.
List<MotionPoseSample> replaySamples(
  String exerciseId, {
  String source = 'nia',
  bool clearView = false,
  double Function(int ms)? scale,
}) {
  final List<List<Object?>> frames =
      (((_replays[exerciseId]! as Map<String, Object?>)[source]!
                  as Map<String, Object?>)['frames']!
              as List<Object?>)
          .cast<List<Object?>>();
  List<double> read(List<Object?> frame) => <double>[
    for (final Object? value in frame[1]! as List<Object?>)
      (value! as num).toDouble(),
  ];
  final List<double> rest = read(
    frames.firstWhere((List<Object?> frame) => frame[1] != null),
  );
  final _Projection projection = _Projection(<List<double>>[
    for (final List<Object?> frame in frames)
      if (frame[1] != null) read(frame),
  ]);
  return <MotionPoseSample>[
    for (final List<Object?> frame in frames)
      _sample(
        frame[0]! as int,
        frame[1] == null ? null : read(frame),
        rest,
        projection,
        scale?.call(frame[0]! as int) ?? 1,
        clearView ? 0.9 : 0,
      ),
  ];
}

/// Opens the closed row [title], such as "Measurements" under "Details".
Future<void> openRow(WidgetTester tester, String title) async {
  await tester.ensureVisible(find.text(title).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(title).first);
  await tester.pumpAndSettle();
}

/// [count] stored repetitions with the same score and range of motion.
List<MotionSessionRep> repetitionsOf(
  int count, {
  double score = 80,
  double rangePercent = 90,
}) => <MotionSessionRep>[
  for (int index = 1; index <= count; index += 1)
    MotionSessionRep(
      index: index,
      side: 'both',
      // About what the arm raise of the reference video measures.
      romDeg: rangePercent * 0.89,
      romPctOfReference: rangePercent,
      tempoSeconds: 2.4,
      overallScore: score,
    ),
];

/// Fits the whole movement into a 3:4 picture.
class _Projection {
  _Projection(List<List<double>> frames) {
    double left = double.infinity, top = double.infinity;
    double right = double.negativeInfinity, bottom = double.negativeInfinity;
    for (final List<double> points in frames) {
      for (int at = 0; at < points.length; at += 4) {
        if (points[at + 3] < 600) continue;
        left = math.min(left, points[at] / 10000);
        right = math.max(right, points[at] / 10000);
        top = math.min(top, points[at + 1] / 10000);
        bottom = math.max(bottom, points[at + 1] / 10000);
      }
    }
    _center = Offset((left + right) / 2, (top + bottom) / 2);
    _scale = 0.86 / math.max((right - left) * 4 / 3, bottom - top);
  }

  late final Offset _center;
  late final double _scale;

  double x(double world) => 0.5 + (world - _center.dx) * _scale * 4 / 3;
  double y(double world) => 0.5 + (world - _center.dy) * _scale;
}

MotionPoseSample _sample(
  int ms,
  List<double>? points,
  List<double> rest,
  _Projection projection,
  double scale,
  double minimumVisibility,
) {
  if (points == null) {
    return MotionPoseSample(
      detection: MotionPoseDetection.empty(timestampMs: ms),
      frameWidth: 480,
      frameHeight: 640,
    );
  }
  MotionPoseLandmark at(int index) {
    double axis(int offset) {
      final double still = rest[index * 4 + offset];
      return (still + scale * (points[index * 4 + offset] - still)) / 10000;
    }

    final double visibility = math.max(
      points[index * 4 + 3] / 1000,
      minimumVisibility,
    );
    return MotionPoseLandmark(
      x: axis(0),
      y: axis(1),
      z: axis(2),
      visibility: visibility,
      presence: visibility,
    );
  }

  final List<MotionPoseLandmark> world = <MotionPoseLandmark>[
    for (int index = 0; index < 33; index += 1) at(index),
  ];
  return MotionPoseSample(
    detection: MotionPoseDetection(
      timestampMs: ms,
      worldLandmarks: world,
      normalizedLandmarks: <MotionPoseLandmark>[
        for (final MotionPoseLandmark point in world)
          MotionPoseLandmark(
            x: projection.x(point.x),
            y: projection.y(point.y),
            z: 0,
            visibility: point.visibility,
            presence: point.presence,
          ),
      ],
      inferenceMs: 5,
    ),
    frameWidth: 480,
    frameHeight: 640,
  );
}

MotionVideoAnalysis analysisOf(
  List<MotionPoseSample> samples, {
  bool trimmed = false,
  bool otherPeopleVisible = false,
}) {
  final Duration length = Duration(
    milliseconds: samples.last.detection.timestampMs,
  );
  return MotionVideoAnalysis(
    samples: samples,
    width: 480,
    height: 640,
    duration: length,
    sourceDuration: length,
    trimmed: trimmed,
    otherPeopleVisible: otherPeopleVisible,
  );
}

/// Runs the real comparison without an isolate, which a widget test cannot
/// wait for.
class SyncMotionAnalyzer extends MotionCoachAnalyzer {
  const SyncMotionAnalyzer();

  @override
  Future<MotionAnalysisResult> analyze({
    required List<PoseFrame> frames,
    required int width,
    required int height,
    required Map<String, Object?> template,
    double? usualRomDeg,
    String? runtime,
  }) async => analyzeMotion(
    frames: frames,
    width: width,
    height: height,
    template: template,
    usualRomDeg: usualRomDeg,
    runtime: 'mediapipe_tasks_test',
  );
}

/// A player with no platform. Its position moves only when a test moves it.
class FakeReportPlayer extends MotionReportPlayer {
  FakeReportPlayer(
    this.path, {
    this.length = const Duration(seconds: 26),
    this.ratio = 3 / 4,
    this.picture,
    this.fails = false,
  });

  final String path;
  final Duration length;
  final double ratio;
  final Widget Function(Duration position)? picture;
  final bool fails;
  final List<Duration> seeks = <Duration>[];
  Duration _position = Duration.zero;
  bool _playing = false;
  bool disposed = false;
  double speed = 1;

  void moveTo(Duration position) {
    _position = position;
    notifyListeners();
  }

  /// The platform stops playback at the end of the file.
  void finish() {
    _position = length;
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> open() async {
    if (fails) throw StateError('no decoder');
  }

  @override
  double get aspectRatio => ratio;

  @override
  Duration get duration => length;

  @override
  Duration get position => _position;

  @override
  bool get isPlaying => _playing;

  @override
  Future<void> play() async {
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    moveTo(position);
  }

  @override
  Future<void> setSpeed(double speed) async => this.speed = speed;

  @override
  Widget buildPicture() =>
      picture?.call(_position) ?? const ColoredBox(color: Color(0xFF33415C));

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

/// The report's platform access, driven by a test.
class FakeReportPlatform {
  FakeReportPlatform({this.playerFails = false, this.picture});

  final bool playerFails;
  final Widget Function(String path, Duration position)? picture;
  final List<FakeReportPlayer> players = <FakeReportPlayer>[];
  final List<StreamController<MotionVideoAnalysisEvent>> reads =
      <StreamController<MotionVideoAnalysisEvent>>[];
  final List<String> readPaths = <String>[];
  final List<String> shared = <String>[];
  final List<Object?> picks = <Object?>[];
  bool readCancelled = false;

  FakeReportPlayer get person =>
      players.firstWhere((FakeReportPlayer p) => !p.path.startsWith('assets/'));
  FakeReportPlayer get guide =>
      players.firstWhere((FakeReportPlayer p) => p.path.startsWith('assets/'));

  late final MotionReportTools tools = MotionReportTools(
    measure: const SyncMotionAnalyzer(),
    pickVideo: (_) async {
      final Object? next = picks.removeAt(0);
      if (next is Exception) throw next;
      return next as String?;
    },
    readVideo: (String path, _) {
      readPaths.add(path);
      final StreamController<MotionVideoAnalysisEvent> read =
          StreamController<MotionVideoAnalysisEvent>(
            onCancel: () => readCancelled = true,
          );
      reads.add(read);
      return read.stream;
    },
    openPlayer: (String path, {required bool isAsset}) {
      final FakeReportPlayer player = FakeReportPlayer(
        path,
        fails: playerFails && !isAsset,
        ratio: isAsset ? 648 / 480 : 3 / 4,
        picture: picture == null ? null : (at) => picture!(path, at),
      );
      players.add(player);
      return player;
    },
    shareVideo: (String path, _) async {
      shared.add(path);
      return true;
    },
  );

  void progress(double fraction) =>
      reads.last.add(MotionVideoAnalysisProgress(fraction));

  void complete(MotionVideoAnalysis analysis) {
    reads.last
      ..add(const MotionVideoAnalysisProgress(1))
      ..add(MotionVideoAnalysisCompleted(analysis));
    unawaited(reads.last.close());
  }

  void fail(MotionVideoFailure failure) {
    reads.last.addError(MotionVideoAnalysisException(failure));
    unawaited(reads.last.close());
  }
}

/// Full size, with one repetition of the arm raise much smaller.
double Function(int ms) shrinkBetween(int fromMs, int toMs, double size) =>
    (int ms) {
      const int blend = 400;
      final double inside = math.min(
        ((ms - fromMs) / blend).clamp(0.0, 1.0),
        ((toMs - ms) / blend).clamp(0.0, 1.0),
      );
      return 1 - inside * (1 - size);
    };
