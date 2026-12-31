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
      '27,-620 31,-657 31,-658 31,-658 -2,-650 -1,-651 -2,-652 '
      '82,-639 -68,-620 52,-595 8,-587 196,-475 -156,-467 425,-480 '
      '-419,-469 633,-496 -669,-505 687,-492 -735,-510 678,-500 -748,-522 '
      '640,-493 -685,-506 122,8 -123,-8 83,147 -121,115 92,166 '
      '-89,168 96,174 -89,179 60,161 -94,145',
  'seated_bilateral_elbow_flexion':
      '31,-597 39,-635 39,-635 39,-636 8,-633 8,-633 8,-635 '
      '86,-608 -62,-607 51,-569 9,-565 165,-397 -142,-418 178,-179 '
      '-196,-188 183,-333 -182,-288 171,-360 -169,-313 181,-393 -175,-345 '
      '182,-353 -174,-305 121,9 -121,-9 61,195 -110,187 96,482 '
      '-130,459 106,520 -137,494 116,542 -166,511',
  'standing_hip_flexion':
      '94,-602 75,-642 75,-642 75,-643 61,-634 62,-635 61,-636 '
      '1,-634 -55,-606 74,-578 56,-570 57,-469 -116,-417 185,-293 '
      '18,-215 428,-234 263,-153 485,-213 325,-124 498,-228 346,-172 '
      '443,-232 288,-163 83,-40 -84,40 310,-43 -8,427 239,291 '
      '-29,793 237,334 -28,839 302,428 32,894',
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
