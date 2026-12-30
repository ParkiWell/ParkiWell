import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const String motionPoseModelName = 'pose_landmarker_lite';
const String motionPoseModelVersion =
    'sha256:59929e1d1ee95287735ddd833b19cf4ac46d29bc7afddbbf6753c459690d574a';
// Vendored into app assets: depending on another package's private asset
// layout turned every dependency bump into a runtime integrity failure.
const String _modelAsset = 'assets/motion/models/pose_landmarker_lite.task';
const String _modelSha256 =
    '59929e1d1ee95287735ddd833b19cf4ac46d29bc7afddbbf6753c459690d574a';

/// Channel shared by live detection and video file analysis.
const MethodChannel motionPoseChannel = MethodChannel(
  'com.parkiwell.app/motion_pose',
);

/// Runs live camera frames through the native pose model.
///
/// Detections always use anatomical left and right in unmirrored image
/// coordinates, whichever way the platform delivers its camera buffers. A
/// mirrored preview therefore needs a mirrored overlay on both platforms.
class MotionPoseBridge {
  MotionPoseBridge({
    MethodChannel channel = motionPoseChannel,
    Future<String> Function() modelPath = ensureMotionPoseModelFile,
  }) : _channel = channel,
       _modelPath = modelPath;

  final MethodChannel _channel;
  final Future<String> Function() _modelPath;
  final MotionMainPersonLock _mainPerson = MotionMainPersonLock();
  bool _initialized = false;

  /// See [MotionMainPersonLock.isHeld].
  set keepsPerson(bool isOn) => _mainPerson.isHeld = isOn;

  Future<void> initialize() async {
    if (_initialized) return;
    _mainPerson.reset();
    final String modelPath = await _modelPath();
    await _channel.invokeMethod<void>('initialize', <String, Object?>{
      'modelPath': modelPath,
    });
    _initialized = true;
  }

  Future<MotionPoseDetection> detect({
    required CameraImage image,
    required int sensorOrientation,
    required bool isFrontCamera,
    required int timestampMs,
  }) async {
    if (!_initialized) {
      throw StateError('MotionPoseBridge must be initialized before detect');
    }

    // The iOS camera plugin rotates buffers upright and mirrors the front
    // camera before delivery, but still reports a 90 degree sensor. Android
    // delivers raw sensor buffers that need the reported rotation.
    final bool isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    final int rotationDegrees = isIOS ? 0 : sensorOrientation;
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('detect', <String, Object?>{
          'planes': image.planes
              .map((Plane plane) => plane.bytes)
              .toList(growable: false),
          'rowStrides': image.planes
              .map((Plane plane) => plane.bytesPerRow)
              .toList(growable: false),
          'pixelStrides': image.planes
              .map((Plane plane) => plane.bytesPerPixel ?? 1)
              .toList(growable: false),
          'width': image.width,
          'height': image.height,
          'format': image.format.group.name,
          'rotationDegrees': rotationDegrees,
          'isFrontCamera': isFrontCamera,
          'timestampMs': timestampMs,
        });

    if (raw == null) {
      return MotionPoseDetection.empty(timestampMs: timestampMs);
    }
    final bool swapsDimensions = rotationDegrees.abs() % 180 == 90;
    final double aspectRatio = swapsDimensions
        ? image.height / image.width
        : image.width / image.height;
    final MotionPoseDetection detection = _mainPerson.select(
      MotionPoseDetection.candidatesFromMap(raw),
      timestampMs: timestampMs,
      aspectRatio: aspectRatio,
    );
    return isIOS && isFrontCamera
        ? detection.withSidesSwapped(flipImageX: true)
        : detection;
  }

  Future<void> dispose() async {
    if (!_initialized) return;
    _initialized = false;
    await _channel.invokeMethod<void>('dispose');
  }
}

/// Path of the last successfully verified model file. Session restarts
/// and lifecycle resumes reuse it instead of re-hashing several MB.
String? _verifiedModelPath;
Future<String>? _modelFileInFlight;

/// Return the path of the verified pose model, installing it when missing.
///
/// Concurrent callers share one installation, so the camera and a video
/// analysis never read a file the other is still writing.
Future<String> ensureMotionPoseModelFile() => _modelFileInFlight ??=
    _ensureModelFile().whenComplete(() => _modelFileInFlight = null);

Future<String> _ensureModelFile() async {
  final String? verified = _verifiedModelPath;
  if (verified != null && await File(verified).exists()) {
    return verified;
  }

  final Directory directory = await getApplicationSupportDirectory();
  final File file = File('${directory.path}/$motionPoseModelName.task');
  if (await file.exists()) {
    final Uint8List existing = await file.readAsBytes();
    // Hash off the UI isolate: the model is several MB and this runs
    // during camera startup.
    final String digest = await Isolate.run(
      () => sha256.convert(existing).toString(),
    );
    if (digest == _modelSha256) {
      _verifiedModelPath = file.path;
      return file.path;
    }
  }

  final ByteData asset = await rootBundle.load(_modelAsset);
  final Uint8List bytes = asset.buffer.asUint8List(
    asset.offsetInBytes,
    asset.lengthInBytes,
  );
  final String digest = await Isolate.run(
    () => sha256.convert(bytes).toString(),
  );
  if (digest != _modelSha256) {
    throw StateError('Bundled pose model failed its integrity check');
  }
  await file.writeAsBytes(bytes, flush: true);
  _verifiedModelPath = file.path;
  return file.path;
}

class MotionPoseDetection {
  const MotionPoseDetection({
    required this.timestampMs,
    required this.normalizedLandmarks,
    required this.worldLandmarks,
    required this.inferenceMs,
    this.poseCount = 1,
  });

  factory MotionPoseDetection.empty({required int timestampMs}) =>
      MotionPoseDetection(
        timestampMs: timestampMs,
        normalizedLandmarks: null,
        worldLandmarks: null,
        inferenceMs: 0,
        poseCount: 0,
      );

  factory MotionPoseDetection.fromMap(Map<Object?, Object?> raw) {
    final int timestampMs = (raw['timestampMs']! as num).toInt();
    return MotionPoseDetection(
      timestampMs: timestampMs,
      normalizedLandmarks: _landmarks(raw['landmarks']),
      worldLandmarks: _landmarks(raw['worldLandmarks']),
      inferenceMs: (raw['inferenceMs'] as num?)?.toDouble() ?? 0,
      poseCount: (raw['poseCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// Every person in a native detection map, each as a one-person detection.
  ///
  /// The map describes the first person at its top level and any further
  /// people, in the same format, under `others`.
  static List<MotionPoseDetection> candidatesFromMap(
    Map<Object?, Object?> raw,
  ) {
    final MotionPoseDetection first = MotionPoseDetection.fromMap(raw);
    if (first.normalizedLandmarks == null) {
      return const <MotionPoseDetection>[];
    }
    return <MotionPoseDetection>[
      first._asOnePerson(),
      for (final Object? other in raw['others'] as List<Object?>? ?? const [])
        if (other is Map<Object?, Object?>)
          MotionPoseDetection(
            timestampMs: first.timestampMs,
            normalizedLandmarks: _landmarks(other['landmarks']),
            worldLandmarks: _landmarks(other['worldLandmarks']),
            inferenceMs: first.inferenceMs,
          ),
    ];
  }

  MotionPoseDetection _asOnePerson() => _copy(poseCount: 1);

  MotionPoseDetection _copy({
    List<MotionPoseLandmark>? normalizedLandmarks,
    List<MotionPoseLandmark>? worldLandmarks,
    int? poseCount,
  }) => MotionPoseDetection(
    timestampMs: timestampMs,
    normalizedLandmarks: normalizedLandmarks ?? this.normalizedLandmarks,
    worldLandmarks: worldLandmarks ?? this.worldLandmarks,
    inferenceMs: inferenceMs,
    poseCount: poseCount ?? this.poseCount,
  );

  /// Correct a detection made on a mirrored image.
  ///
  /// The model labels sides from appearance, so a mirrored left arm comes
  /// back as a right arm. This swaps every left/right pair and mirrors the
  /// world coordinates. [flipImageX] also mirrors the image coordinates, for
  /// callers that want positions in the unmirrored image.
  MotionPoseDetection withSidesSwapped({required bool flipImageX}) => _copy(
    normalizedLandmarks: _swapSides(
      normalizedLandmarks,
      (double x) => flipImageX ? 1 - x : x,
    ),
    worldLandmarks: _swapSides(worldLandmarks, (double x) => -x),
  );

  /// Mirror the image coordinates and keep the side labels.
  MotionPoseDetection withImageXFlipped() => _copy(
    normalizedLandmarks: normalizedLandmarks
        ?.map((MotionPoseLandmark point) => point._withX(1 - point.x))
        .toList(growable: false),
  );

  static List<MotionPoseLandmark>? _swapSides(
    List<MotionPoseLandmark>? points,
    double Function(double x) mapX,
  ) {
    if (points == null) return null;
    return List<MotionPoseLandmark>.generate(points.length, (int index) {
      final MotionPoseLandmark point = points[_oppositeSide(index)];
      return point._withX(mapX(point.x));
    }, growable: false);
  }

  /// The BlazePose layout: the nose, three landmarks per eye (left eye
  /// first), then alternating left and right points.
  static int _oppositeSide(int index) => switch (index) {
    0 => 0,
    <= 3 => index + 3,
    <= 6 => index - 3,
    _ => index.isOdd ? index + 1 : index - 1,
  };

  final int timestampMs;
  final List<MotionPoseLandmark>? normalizedLandmarks;
  final List<MotionPoseLandmark>? worldLandmarks;
  final double inferenceMs;
  final int poseCount;

  bool get hasCompletePose =>
      normalizedLandmarks?.length == 33 && worldLandmarks?.length == 33;

  static List<MotionPoseLandmark>? _landmarks(Object? value) {
    if (value is! List<Object?> || value.length != 33) return null;
    // Read fields directly: copying each landmark map allocated 66 extra
    // maps per frame in the hottest loop of the app.
    return value
        .map(
          (Object? entry) =>
              MotionPoseLandmark.fromMap(entry! as Map<Object?, Object?>),
        )
        .toList(growable: false);
  }
}

class MotionPoseLandmark {
  const MotionPoseLandmark({
    required this.x,
    required this.y,
    required this.z,
    required this.visibility,
    required this.presence,
  });

  factory MotionPoseLandmark.fromMap(Map<Object?, Object?> raw) =>
      MotionPoseLandmark(
        x: (raw['x']! as num).toDouble(),
        y: (raw['y']! as num).toDouble(),
        z: (raw['z']! as num).toDouble(),
        visibility: (raw['visibility'] as num?)?.toDouble() ?? 0,
        presence: (raw['presence'] as num?)?.toDouble() ?? 0,
      );

  final double x;
  final double y;
  final double z;
  final double visibility;
  final double presence;

  MotionPoseLandmark _withX(double value) => MotionPoseLandmark(
    x: value,
    y: y,
    z: z,
    visibility: visibility,
    presence: presence,
  );
}

/// Torso position and size of one detected person, in units of image height.
class MotionTorsoBox {
  const MotionTorsoBox._(
    this._x,
    this._y,
    this.size,
    this.visibility, {
    required this.offCenter,
  });

  /// Return null when the detection has no landmarks.
  static MotionTorsoBox? of(
    MotionPoseDetection detection, {
    required double aspectRatio,
  }) {
    final List<MotionPoseLandmark>? points = detection.normalizedLandmarks;
    if (points == null || points.length != 33) return null;
    final double shoulderX = (points[11].x + points[12].x) / 2 * aspectRatio;
    final double shoulderY = (points[11].y + points[12].y) / 2;
    final double hipX = (points[23].x + points[24].x) / 2 * aspectRatio;
    final double hipY = (points[23].y + points[24].y) / 2;
    final double dx = shoulderX - hipX;
    final double dy = shoulderY - hipY;
    return MotionTorsoBox._(
      (shoulderX + hipX) / 2,
      (shoulderY + hipY) / 2,
      math.max(0.01, math.sqrt(dx * dx + dy * dy)),
      (points[11].visibility +
              points[12].visibility +
              points[23].visibility +
              points[24].visibility) /
          4,
      offCenter: ((shoulderX + hipX) / 2 / aspectRatio - 0.5).abs(),
    );
  }

  final double _x;
  final double _y;
  final double size;
  final double visibility;

  /// Distance from the middle of the picture, as a share of its width.
  final double offCenter;

  /// How unlike the same person two boxes are. Zero is identical, and 1 is
  /// roughly one torso length of movement.
  double differenceFrom(MotionTorsoBox other) {
    final double dx = _x - other._x;
    final double dy = _y - other._y;
    return math.sqrt(dx * dx + dy * dy) / ((size + other.size) / 2) +
        math.log(size / other.size).abs();
  }

  /// Largest [differenceFrom] that still counts as the same person after
  /// [gapMs] without seeing them.
  static double toleranceAfter(int gapMs) => 1 + math.min(1, gapMs / 1000);
}

/// Follows one person through live detections when others are in shot.
///
/// The clearly larger person is chosen first and then followed by position.
/// Between people of similar size, it is the one in the middle, where the
/// outline is, so a helper can stay beside the person. When that does not
/// decide it, the detection keeps its full pose count so the capture screen
/// can ask the person to stay in the middle.
class MotionMainPersonLock {
  static const int _releaseAfterMs = 1500;

  /// How long someone else is remembered while only the person is found.
  static const int _forgetAfterMs = 3000;

  /// Boxes that differ by less than this are in the same place. Each repetition
  /// ends where it began, so the person returns to theirs after an absence.
  static const double _samePlace = 0.5;
  static const double _clearlyLarger = 1.15;
  static const double _samePersonTwice = 0.2;

  /// Two people at arm's length are about 0.3 apart at the usual distance.
  static const double _middle = 0.17;

  MotionTorsoBox? _last;
  int _lastSeenMs = 0;

  /// Where the other people are, as far as they were seen beside the person.
  List<({MotionTorsoBox box, int seenMs})> _others = const [];

  /// Whether only the same person is followed, however long they are away. A
  /// helper who stays in view, or who shows the movement, is then not measured.
  bool isHeld = false;

  void reset() {
    _last = null;
    _others = const [];
  }

  MotionPoseDetection select(
    List<MotionPoseDetection> candidates, {
    required int timestampMs,
    required double aspectRatio,
  }) {
    final List<(MotionPoseDetection, MotionTorsoBox)> people = distinctPeople(
      candidates,
      aspectRatio: aspectRatio,
    );
    final int gapMs = timestampMs - _lastSeenMs;
    if (gapMs < 0 || (gapMs > _releaseAfterMs && !isHeld)) reset();

    final MotionTorsoBox? last = _last;
    final bool isAway = gapMs > _releaseAfterMs;
    if (last != null) _removeOthers(people, last, timestampMs, isAway);
    if (people.isEmpty) {
      return MotionPoseDetection.empty(timestampMs: timestampMs);
    }
    final List<(MotionPoseDetection, MotionTorsoBox)> everyone = List.of(
      people,
    );
    if (last != null) {
      people.sort(
        (a, b) =>
            a.$2.differenceFrom(last).compareTo(b.$2.differenceFrom(last)),
      );
      final double limit = isAway
          ? _samePlace
          : MotionTorsoBox.toleranceAfter(gapMs);
      if (people.first.$2.differenceFrom(last) > limit) {
        // Only someone else is visible. Their movement must not be measured.
        return MotionPoseDetection.empty(timestampMs: timestampMs);
      }
    } else {
      people.sort((a, b) => b.$2.size.compareTo(a.$2.size));
      final double largest = people.first.$2.size;
      people.removeWhere(
        (person) => largest >= person.$2.size * _clearlyLarger,
      );
      if (people.length > 1) {
        people.sort((a, b) => a.$2.offCenter.compareTo(b.$2.offCenter));
        if (people[0].$2.offCenter > _middle ||
            people[1].$2.offCenter <= _middle) {
          return people.first.$1._copy(poseCount: everyone.length);
        }
      }
    }
    final MotionTorsoBox box = _last = people.first.$2;
    _lastSeenMs = timestampMs;
    _others = [
      for (final other in _others)
        if (timestampMs - other.seenMs <= _forgetAfterMs) other,
      // A box in the same place can be the person, found twice.
      for (final (_, MotionTorsoBox other) in everyone)
        if (other.differenceFrom(box) >= _samePlace)
          (box: other, seenMs: timestampMs),
    ];
    return people.first.$1;
  }

  /// Takes everyone out of [people] who is nearer to where someone else was
  /// than to [last], where the person was. While the person [isAway], someone
  /// else can also move to their place, and stays someone else there.
  void _removeOthers(
    List<(MotionPoseDetection, MotionTorsoBox)> people,
    MotionTorsoBox last,
    int timestampMs,
    bool isAway,
  ) {
    _others = _others.map((other) {
      people.sort(
        (a, b) => a.$2
            .differenceFrom(other.box)
            .compareTo(b.$2.differenceFrom(other.box)),
      );
      final MotionTorsoBox? nearest = people.firstOrNull?.$2;
      if (nearest == null) return other;
      final int unseenMs = timestampMs - other.seenMs;
      final double difference = nearest.differenceFrom(other.box);
      final bool isNearer =
          difference < nearest.differenceFrom(last) &&
          difference <= MotionTorsoBox.toleranceAfter(unseenMs);
      final bool isFollowed =
          isAway && difference < _samePlace && unseenMs <= _releaseAfterMs;
      if (!isNearer && !isFollowed) return other;
      people.removeAt(0);
      return (box: nearest, seenMs: timestampMs);
    }).toList();
  }

  /// Pair each candidate with its torso and drop repeated detections of the
  /// same person.
  static List<(MotionPoseDetection, MotionTorsoBox)> distinctPeople(
    List<MotionPoseDetection> candidates, {
    required double aspectRatio,
  }) {
    final List<(MotionPoseDetection, MotionTorsoBox)> people = [];
    for (final MotionPoseDetection candidate in candidates) {
      final MotionTorsoBox? box = MotionTorsoBox.of(
        candidate,
        aspectRatio: aspectRatio,
      );
      if (box == null ||
          people.any(
            (person) => person.$2.differenceFrom(box) < _samePersonTwice,
          )) {
        continue;
      }
      people.add((candidate, box));
    }
    return people;
  }
}
