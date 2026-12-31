import 'dart:ui';

/// The guide at the peak of its movement as a camera in front of the person sees
/// it: 33 landmarks as x and y in millimeters, y pointing down.
///
/// Only exercises whose difference can be seen from the front are here. A
/// forward reach or a raised heel mostly changes the distance to the camera, and
/// a picture of it would show arrows to someone who copies the guide exactly.
///
/// Written by scripts/build-front-poses.dart.
const Map<String, String> _poses = <String, String>{
  'seated_bilateral_lateral_arm_raise':
      '30,-615 34,-653 34,-654 34,-654 1,-646 1,-647 1,-648 '
      '82,-639 -69,-620 54,-592 10,-584 196,-478 -160,-469 428,-469 '
      '-420,-453 647,-469 -668,-474 703,-460 -732,-476 697,-469 -747,-489 '
      '656,-466 -684,-474 122,8 -123,-8 98,184 -138,143 105,171 '
      '-94,168 111,177 -92,179 83,192 -91,177',
  'standing_hip_flexion':
      '62,-607 63,-646 64,-646 64,-647 30,-639 31,-640 31,-641 '
      '88,-634 -64,-615 76,-582 31,-575 176,-448 -102,-441 254,-261 '
      '32,-229 436,-186 275,-135 478,-163 338,-85 486,-168 363,-115 '
      '445,-179 302,-133 85,28 -85,-28 53,426 138,-101 5,780 '
      '178,291 7,827 177,340 106,903 222,421',
};

/// See [_poses]. Null for an exercise that a front view does not explain.
List<Offset>? frontPoseOf(String exerciseId) => switch (_poses[exerciseId]) {
  null => null,
  final String points => <Offset>[
    for (final String point in points.split(' '))
      if (point.split(',') case <String>[final String x, final String y])
        Offset(double.parse(x), double.parse(y)),
  ],
};
