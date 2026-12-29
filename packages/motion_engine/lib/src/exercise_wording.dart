/// Reviewed wording for every exercise, shared by live cues and reports.
///
/// Nothing here is generated at run time. A sentence that a person can hear
/// or read comes from this file, from the exercise specification, or from the
/// fixed templates in the report builder.
library;

final class ExerciseWording {
  const ExerciseWording({
    required this.plural,
    required this.outward,
    required this.back,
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

  /// "lowering them"
  final String back;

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

const Map<String, ExerciseWording> _wording = <String, ExerciseWording>{
  'seated_bilateral_lateral_arm_raise': ExerciseWording(
    plural: 'arm raises',
    outward: 'raising your arms',
    back: 'lowering them',
    expectedCue: 'Let’s raise both arms to the side.',
    bothSidesCue: 'Raise both arms together.',
    largerTip:
        'If comfortable, raise your arms slightly higher before lowering them.',
    slowerTip: 'Try raising and lowering your arms at a slower, steadier pace.',
  ),
  'seated_bilateral_forward_reach': ExerciseWording(
    plural: 'forward reaches',
    outward: 'reaching forward',
    back: 'bringing your arms back',
    expectedCue: 'Let’s reach both arms forward.',
    bothSidesCue: 'Reach with both arms together.',
    largerTip:
        'If comfortable, reach slightly farther forward and up before bringing your arms back.',
    slowerTip: 'Try reaching forward and returning at a slower, steadier pace.',
  ),
  'seated_bilateral_elbow_flexion': ExerciseWording(
    plural: 'elbow bends',
    outward: 'bending your elbows',
    back: 'straightening them',
    expectedCue: 'Let’s bend both elbows.',
    bothSidesCue: 'Bend both elbows together.',
    largerTip:
        'If comfortable, bring your hands slightly closer to your shoulders, then straighten your arms fully.',
    slowerTip:
        'Try bending and straightening your elbows at a slower, steadier pace.',
  ),
  'seated_alternating_march': ExerciseWording(
    plural: 'marching steps',
    outward: 'lifting your knee',
    back: 'lowering it',
    expectedCue: 'Let’s march, one knee at a time.',
    bothSidesCue: 'March with both legs in turn.',
    largerTip:
        'If comfortable, lift each knee slightly higher while sitting tall.',
    slowerTip:
        'Try placing each foot on the floor before lifting the other knee.',
    limbs: 'legs',
    limb: 'leg',
  ),
  'seated_knee_extension': ExerciseWording(
    plural: 'knee extensions',
    outward: 'straightening your knee',
    back: 'lowering your foot',
    expectedCue: 'Let’s straighten one knee at a time.',
    bothSidesCue: 'Use both legs in turn.',
    largerTip:
        'If comfortable, straighten each knee slightly more before lowering your foot.',
    slowerTip: 'Try lowering each foot more slowly.',
    limbs: 'legs',
    limb: 'leg',
  ),
  'seated_heel_raise': ExerciseWording(
    plural: 'seated heel raises',
    outward: 'lifting your heels',
    back: 'lowering them',
    expectedCue: 'Let’s lift both heels.',
    bothSidesCue: 'Lift both heels together.',
    largerTip:
        'If comfortable, press through the balls of your feet and lift your heels slightly higher.',
    slowerTip: 'Try lowering your heels slowly until they rest on the floor.',
    limbs: 'feet',
    limb: 'foot',
  ),
  'seated_toe_lift': ExerciseWording(
    plural: 'toe lifts',
    outward: 'lifting your toes',
    back: 'lowering them',
    expectedCue: 'Let’s lift the toes of both feet.',
    bothSidesCue: 'Lift both feet together.',
    largerTip:
        'If comfortable, bring your toes slightly closer to your shins while keeping your heels down.',
    slowerTip: 'Try lowering your toes slowly until they rest on the floor.',
    limbs: 'feet',
    limb: 'foot',
  ),
  'seated_lateral_trunk_lean': ExerciseWording(
    plural: 'side leans',
    outward: 'leaning to the side',
    back: 'coming back upright',
    expectedCue: 'Let’s lean gently to each side.',
    bothSidesCue: 'Lean to one side, then the other.',
    largerTip:
        'If comfortable, lean slightly farther to each side while keeping both hips on the chair.',
    slowerTip: 'Try pausing upright for one breath between sides.',
    limbs: 'sides',
    limb: 'side',
  ),
  'seated_upper_body_turn': ExerciseWording(
    plural: 'upper-body turns',
    outward: 'turning your shoulders',
    back: 'coming back to center',
    expectedCue: 'Let’s turn gently to each side.',
    bothSidesCue: 'Turn to one side, then the other.',
    largerTip:
        'If comfortable, turn your chest slightly farther while keeping your hips facing forward.',
    slowerTip: 'Try pausing at the center for one breath between turns.',
    limbs: 'sides',
    limb: 'side',
  ),
  'seated_chest_press': ExerciseWording(
    plural: 'chest presses',
    outward: 'pressing your hands forward',
    back: 'bringing them back',
    expectedCue: 'Let’s press both hands forward.',
    bothSidesCue: 'Press with both hands together.',
    largerTip:
        'If comfortable, straighten your elbows slightly more at the end of each press.',
    slowerTip: 'Try pressing forward and returning at a slower, steadier pace.',
  ),
  'sit_to_stand': ExerciseWording(
    plural: 'sit-to-stands',
    outward: 'standing up',
    back: 'sitting back down',
    expectedCue: 'Let’s stand up, then sit down.',
    bothSidesCue: 'Use both legs together.',
    largerTip:
        'If comfortable, straighten your knees fully at the top before sitting back down.',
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
    expectedCue: 'Let’s lift one knee at a time.',
    bothSidesCue: 'Use both legs in turn.',
    largerTip:
        'Hold your support. If comfortable, lift each knee slightly higher.',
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
    expectedCue: 'Let’s curl one leg at a time.',
    bothSidesCue: 'Use both legs in turn.',
    largerTip:
        'Hold your support. If comfortable, bring each heel slightly closer to your seat.',
    slowerTip: 'Hold your support, and lower each foot slowly to the floor.',
    limbs: 'legs',
    limb: 'leg',
    standing: true,
  ),
  'standing_side_leg_raise': ExerciseWording(
    plural: 'side leg raises',
    outward: 'lifting your leg',
    back: 'lowering it',
    expectedCue: 'Let’s lift one leg to the side.',
    bothSidesCue: 'Use both legs in turn.',
    largerTip:
        'Hold your support. If comfortable, lift each leg slightly farther out to the side.',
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
    expectedCue: 'Let’s lift both heels.',
    bothSidesCue: 'Lift both heels together.',
    largerTip:
        'Hold your support. If comfortable, lift your heels slightly higher.',
    slowerTip: 'Hold your support, and lower your heels slowly to the floor.',
    limbs: 'feet',
    limb: 'foot',
    standing: true,
  ),
  'standing_back_leg_reach': ExerciseWording(
    plural: 'backward leg reaches',
    outward: 'reaching your leg back',
    back: 'bringing it in',
    expectedCue: 'Let’s reach one leg behind you.',
    bothSidesCue: 'Use both legs in turn.',
    largerTip:
        'Hold your support and stay upright. If comfortable, reach each foot slightly farther back.',
    slowerTip: 'Hold your support, and bring each foot back in slowly.',
    limbs: 'legs',
    limb: 'leg',
    standing: true,
  ),
  'supported_shallow_knee_bend': ExerciseWording(
    plural: 'shallow knee bends',
    outward: 'bending your knees',
    back: 'straightening them',
    expectedCue: 'Let’s bend both knees a little.',
    bothSidesCue: 'Bend both knees together.',
    largerTip:
        'Hold your support. If comfortable, bend your knees slightly more.',
    slowerTip: 'Hold your support, and take one slow breath for each bend.',
    limbs: 'legs',
    limb: 'leg',
    standing: true,
  ),
};
