import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'motion_body_painter.dart';
import 'motion_pose_bridge.dart';

/// One detected pose in normalized image coordinates, ready to paint.
///
/// Flat `[x, y, visibility]` triplets for the 33 landmarks. Kept minimal on
/// purpose: this is produced at camera rate, so it must stay cheap to build
/// and must never retain the platform detection object.
class MotionSkeletonFrame {
  MotionSkeletonFrame._(this._values);

  /// Returns null unless the detection holds exactly one complete pose.
  static MotionSkeletonFrame? fromDetection(MotionPoseDetection detection) {
    final List<MotionPoseLandmark>? landmarks = detection.normalizedLandmarks;
    if (detection.poseCount != 1 ||
        landmarks == null ||
        landmarks.length != 33) {
      return null;
    }
    final Float32List values = Float32List(99);
    for (int index = 0; index < 33; index += 1) {
      final MotionPoseLandmark landmark = landmarks[index];
      values[index * 3] = landmark.x;
      values[index * 3 + 1] = landmark.y;
      values[index * 3 + 2] = landmark.visibility < landmark.presence
          ? landmark.visibility
          : landmark.presence;
    }
    return MotionSkeletonFrame._(values);
  }

  final Float32List _values;

  double x(int landmark) => _values[landmark * 3];
  double y(int landmark) => _values[landmark * 3 + 1];
  double visibility(int landmark) => _values[landmark * 3 + 2];
}

const double _minimumVisibility = 0.5;

/// The tracked joints over the live camera.
///
/// The painter listens to [frame] itself, so a new pose repaints this layer
/// and rebuilds nothing.
class MotionSkeletonOverlay extends StatelessWidget {
  const MotionSkeletonOverlay({
    super.key,
    required this.frame,
    required this.mirrored,
    this.emphasized = const <int>{},
  });

  final ValueListenable<MotionSkeletonFrame?> frame;

  /// True when the preview under this overlay is horizontally mirrored, as
  /// front-camera previews are; landmark x coordinates are flipped to match.
  final bool mirrored;
  final Set<int> emphasized;

  @override
  Widget build(BuildContext context) {
    // Purely decorative: the camera preview under it is the content, and
    // announcing per-frame skeleton changes would spam screen readers.
    return ExcludeSemantics(
      child: IgnorePointer(
        child: CustomPaint(
          size: Size.infinite,
          painter: _SkeletonPainter(
            frame: frame,
            mirrored: mirrored,
            emphasized: emphasized,
          ),
        ),
      ),
    );
  }
}

class _SkeletonPainter extends CustomPainter {
  _SkeletonPainter({
    required this.frame,
    required this.mirrored,
    required this.emphasized,
  }) : super(repaint: frame);

  final ValueListenable<MotionSkeletonFrame?> frame;
  final bool mirrored;
  final Set<int> emphasized;

  // Refilled on every frame instead of being allocated again.
  final Map<int, Offset> _joints = <int, Offset>{};

  @override
  void paint(Canvas canvas, Size size) {
    final MotionSkeletonFrame? pose = frame.value;
    if (pose == null) return;
    _joints.clear();
    for (final int joint in trackedJoints) {
      if (pose.visibility(joint) < _minimumVisibility) continue;
      final double x = mirrored ? 1 - pose.x(joint) : pose.x(joint);
      _joints[joint] = Offset(x * size.width, pose.y(joint) * size.height);
    }
    final Offset? left = _joints[11];
    final Offset? right = _joints[12];
    final double shoulders = left == null || right == null
        ? 0
        : (left - right).distance;
    paintTrackedBody(
      canvas,
      _joints,
      unit: math.max(shoulders, size.height * 0.12),
      emphasized: emphasized,
    );
  }

  @override
  bool shouldRepaint(_SkeletonPainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.mirrored != mirrored ||
      oldDelegate.emphasized != emphasized;
}
