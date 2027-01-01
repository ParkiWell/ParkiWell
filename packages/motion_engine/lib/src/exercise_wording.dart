/// Reviewed wording for every exercise, shared by live prompts and reports.
///
/// Nothing here is generated at run time. The app builds its live prompts from
/// these words, and the report builder puts them into fixed templates.
library;

import 'exercise_specs.dart';

final class ExerciseWording {
  const ExerciseWording({
    required this.plural,
    required this.outward,
    required this.back,
    required this.did,
    required this.bothWays,
    this.returning,
    required this.expectedCue,
    required this.bothSidesCue,
    required this.largerTip,
    required this.slowerTip,
    this.limbs = 'arms',
    this.limb = 'arm',
    this.standing = false,
  });

  /// "arm raises", as in "You completed 5 arm raises."
  final String plural;

  /// "raising your arms"
  final String outward;

  /// "lowering them", after [outward] in one sentence.
  final String back;

  /// "raised your arms", as in "You raised your arms about as far as ...". An
  /// exercise that alternates names both sides, because the range is the one of
  /// the whole session.
  final String did;

  /// "Raising and lowering", as in "Raising and lowering speed".
  final String bothWays;

  /// [back] on its own, such as "lowering your arms". Null when [back] already
  /// names what moves.
  final String? returning;

  /// "Raising your arms", as a label beside its time.
  String get outwardLabel => _capitalized(outward);

  /// "Lowering your arms", as a label beside its time.
  String get backLabel => _capitalized(returning ?? back);

  static String _capitalized(String text) =>
      '${text[0].toUpperCase()}${text.substring(1)}';

  /// Spoken when the movement looks like something else.
  final String expectedCue;

  /// Spoken when one side stayed still in a two-sided exercise.
  final String bothSidesCue;

  /// Optional suggestion for a larger range of motion.
  final String largerTip;

  /// Optional suggestion for a slower pace.
  final String slowerTip;
  final String limbs;
  final String limb;
  final bool standing;

  /// Suggestion for staying upright, chosen for where the person's weight is.
  String get uprightTip => standing
      ? 'Keep a hand on your support and your head above your hips.'
      : 'Sit tall with your weight even on both sides of the chair.';
}

ExerciseWording wordingFor(String exerciseId) => _wording[exerciseId]!;

/// What the camera has to see in an exercise, such as "your head, upper body,
/// and both hands". It fits "Keep ... in view."
String partsInViewOf(String exerciseId) {
  final List<String> landmarks = exerciseSpecById(exerciseId).requiredLandmarks;
  bool needs(String part) => landmarks.contains('left_$part');
  return needs('ankle')
      ? 'your head, knees, and both feet'
      : needs('knee')
          ? 'your head, hips, and both knees'
          : needs('wrist')
              ? 'your head, upper body, and both hands'
              : 'your head, shoulders, and hips';
}

/// How to let the camera see an exercise. For the feet, the phone is near the
/// floor.
String cameraTipFor(String exerciseId) {
  final String help = wordingFor(exerciseId).limbs == 'feet'
      ? 'keep the phone low, near the floor, and to have light in front of you.'
      : 'move the phone farther away, set it at about chest height, and have '
          'light in front of you.';
  return 'Keep ${partsInViewOf(exerciseId)} in view the whole time. It may help '
      'to $help';
}

const Map<String, ExerciseWording> _wording = <String, ExerciseWording>{
  'seated_bilateral_lateral_arm_raise': ExerciseWording(
    plural: 'arm raises',
    outward: 'raising your arms',
    back: 'lowering them',
    did: 'raised your arms',
    bothWays: 'Raising and lowering',
    returning: 'lowering your arms',
    expectedCue: 'Raise both arms out to your sides.',
    bothSidesCue: 'Raise both arms together.',
    largerTip:
        'If it feels comfortable, raise your arms a little higher before lowering them.',
    slowerTip: 'Try raising and lowering your arms at a slower, steadier pace.',
  ),
  'seated_bilateral_forward_reach': ExerciseWording(
    plural: 'forward reaches',
    outward: 'reaching forward',
    back: 'bringing your arms back',
    did: 'reached forward',
    bothWays: 'Reaching and returning',
    expectedCue: 'Reach both arms forward.',
    bothSidesCue: 'Reach with both arms together.',
    largerTip:
        'If it feels comfortable, reach a little farther forward and up before bringing your arms back.',
    slowerTip: 'Try reaching forward and returning at a slower, steadier pace.',
  ),
  'seated_bilateral_elbow_flexion': ExerciseWording(
    plural: 'elbow bends',
    outward: 'bending your elbows',
    back: 'straightening them',
    did: 'bent your elbows',
    bothWays: 'Bending and straightening',
    returning: 'straightening your elbows',
    expectedCue: 'Bend both elbows.',
    bothSidesCue: 'Bend both elbows together.',
    largerTip:
        'If it feels comfortable, bring your hands a little closer to your shoulders, then straighten your arms fully.',
    slowerTip:
        'Try bending and straightening your elbows at a slower, steadier pace.',
  ),
  'seated_alternating_march': ExerciseWording(
    plural: 'marching steps',
    outward: 'lifting your knee',
    back: 'lowering it',
    did: 'lifted your knees',
    bothWays: 'Lifting and lowering',
    returning: 'lowering your knee',
    expectedCue: 'March, one knee at a time.',
    bothSidesCue: 'March with both legs in turn.',
    largerTip:
        'If it feels comfortable, lift each knee a little higher while sitting tall.',
    slowerTip:
        'Try placing each foot on the floor before lifting the other knee.',
    limbs: 'legs',
    limb: 'leg',
  ),
  'seated_knee_extension': ExerciseWording(
    plural: 'knee extensions',
    outward: 'straightening your knee',
    back: 'lowering your foot',
    did: 'straightened your knees',
    bothWays: 'Straightening and lowering',
    expectedCue: 'Straighten one knee at a time.',
    bothSidesCue: 'Use both legs in turn.',
    largerTip:
        'If it feels comfortable, straighten each knee a little more before lowering your foot.',
    slowerTip: 'Try lowering each foot more slowly.',
    limbs: 'legs',
    limb: 'leg',
  ),
  'seated_heel_raise': ExerciseWording(
    plural: 'seated heel raises',
    outward: 'lifting your heels',
    back: 'lowering them',
    did: 'lifted your heels',
    bothWays: 'Lifting and lowering',
    returning: 'lowering your heels',
    expectedCue: 'Lift both heels.',
    bothSidesCue: 'Lift both heels together.',
    largerTip:
        'If it feels comfortable, press through the balls of your feet and lift your heels a little higher.',
    slowerTip: 'Try lowering your heels slowly until they rest on the floor.',
    limbs: 'feet',
    limb: 'foot',
  ),
  'seated_toe_lift': ExerciseWording(
    plural: 'toe lifts',
    outward: 'lifting your toes',
    back: 'lowering them',
    did: 'lifted your toes',
    bothWays: 'Lifting and lowering',
    returning: 'lowering your toes',
    expectedCue: 'Lift the toes of both feet.',
    bothSidesCue: 'Lift the toes of both feet together.',
    largerTip:
        'If it feels comfortable, bring your toes a little closer to your shins while keeping your heels down.',
    slowerTip: 'Try lowering your toes slowly until they rest on the floor.',
    limbs: 'feet',
    limb: 'foot',
  ),
  'seated_lateral_trunk_lean': ExerciseWording(
    plural: 'side leans',
    outward: 'leaning to the side',
    back: 'coming back upright',
    did: 'leaned to the side',
    bothWays: 'Leaning and returning',
    expectedCue: 'Lean gently to each side.',
    bothSidesCue: 'Lean to one side, then the other.',
    largerTip:
        'If it feels comfortable, lean a little farther to each side while keeping both hips on the chair.',
    slowerTip: 'Try pausing upright for one breath between sides.',
    limbs: 'sides',
    limb: 'side',
  ),
  'seated_upper_body_turn': ExerciseWording(
    plural: 'upper-body turns',
    outward: 'turning your shoulders',
    back: 'coming back to center',
    did: 'turned to the side',
    bothWays: 'Turning and returning',
    expectedCue: 'Turn gently to each side.',
    bothSidesCue: 'Turn to one side, then the other.',
    largerTip:
        'If it feels comfortable, turn your chest a little farther while keeping your hips facing forward.',
    slowerTip: 'Try pausing at the center for one breath between turns.',
    limbs: 'sides',
    limb: 'side',
  ),
  'seated_chest_press': ExerciseWording(
    plural: 'chest presses',
    outward: 'pushing your hands forward',
    back: 'bringing them back',
    did: 'pushed your hands forward',
    bothWays: 'Pushing and returning',
    returning: 'bringing your hands back',
    expectedCue: 'Press both hands forward.',
    bothSidesCue: 'Press with both hands together.',
    largerTip:
        'If it feels comfortable, straighten your elbows a little more at the end of each press.',
    slowerTip: 'Try pressing forward and returning at a slower, steadier pace.',
  ),
  'sit_to_stand': ExerciseWording(
    plural: 'sit-to-stands',
    outward: 'standing up',
    back: 'sitting back down',
    did: 'straightened your knees',
    bothWays: 'Standing and sitting',
    expectedCue: 'Stand up, then sit down.',
    bothSidesCue: 'Use both legs together.',
    largerTip:
        'If it feels comfortable, straighten your knees fully at the top before sitting back down.',
    slowerTip:
        'Rest your hands on the chair if you need to, and lower yourself slowly.',
    limbs: 'legs',
    limb: 'leg',
    standing: true,
  ),
  'standing_hip_flexion': ExerciseWording(
    plural: 'knee raises',
    outward: 'lifting your knee',
    back: 'lowering it',
    did: 'lifted your knees',
    bothWays: 'Lifting and lowering',
    returning: 'lowering your knee',
    expectedCue: 'Lift one knee at a time.',
    bothSidesCue: 'Use both legs in turn.',
    largerTip:
        'Hold your support. If it feels comfortable, lift each knee a little higher.',
    slowerTip:
        'Hold your support, and place each foot on the floor before lifting the other knee.',
    limbs: 'legs',
    limb: 'leg',
    standing: true,
  ),
  'standing_knee_flexion': ExerciseWording(
    plural: 'leg curls',
    outward: 'bringing your heel up',
    back: 'lowering your foot',
    did: 'bent your knees',
    bothWays: 'Bending and lowering',
    expectedCue: 'Bring one heel back at a time.',
    bothSidesCue: 'Use both legs in turn.',
    largerTip:
        'Hold your support. If it feels comfortable, bring each heel up a little higher behind you.',
    slowerTip: 'Hold your support, and lower each foot slowly to the floor.',
    limbs: 'legs',
    limb: 'leg',
    standing: true,
  ),
  'standing_side_leg_raise': ExerciseWording(
    plural: 'side leg raises',
    outward: 'lifting your leg',
    back: 'lowering it',
    did: 'lifted your legs',
    bothWays: 'Lifting and lowering',
    returning: 'lowering your leg',
    expectedCue: 'Lift one leg to the side.',
    bothSidesCue: 'Use both legs in turn.',
    largerTip:
        'Hold your support. If it feels comfortable, lift each leg a little farther out to the side.',
    slowerTip:
        'Hold your support, and lower each leg slowly beside the other one.',
    limbs: 'legs',
    limb: 'leg',
    standing: true,
  ),
  'standing_heel_raise': ExerciseWording(
    plural: 'heel raises',
    outward: 'rising onto your toes',
    back: 'lowering your heels',
    did: 'lifted your heels',
    bothWays: 'Rising and lowering',
    expectedCue: 'Lift both heels.',
    bothSidesCue: 'Lift both heels together.',
    largerTip:
        'Hold your support. If it feels comfortable, lift your heels a little higher.',
    slowerTip: 'Hold your support, and lower your heels slowly to the floor.',
    limbs: 'feet',
    limb: 'foot',
    standing: true,
  ),
  'standing_back_leg_reach': ExerciseWording(
    plural: 'backward leg reaches',
    outward: 'reaching your leg back',
    back: 'bringing it in',
    did: 'reached your legs back',
    bothWays: 'Reaching and returning',
    returning: 'bringing your leg in',
    expectedCue: 'Reach one leg behind you.',
    bothSidesCue: 'Use both legs in turn.',
    largerTip:
        'Hold your support and stay upright. If it feels comfortable, reach each foot a little farther back.',
    slowerTip: 'Hold your support, and bring each foot back in slowly.',
    limbs: 'legs',
    limb: 'leg',
    standing: true,
  ),
  'supported_shallow_knee_bend': ExerciseWording(
    plural: 'shallow knee bends',
    outward: 'bending your knees',
    back: 'straightening them',
    did: 'bent your knees',
    bothWays: 'Bending and straightening',
    returning: 'straightening your knees',
    expectedCue: 'Bend both knees a little.',
    bothSidesCue: 'Bend both knees together.',
    largerTip:
        'Hold your support. If it feels comfortable, bend your knees a little more.',
    slowerTip: 'Hold your support, and take one slow breath for each bend.',
    limbs: 'legs',
    limb: 'leg',
    standing: true,
  ),
};
