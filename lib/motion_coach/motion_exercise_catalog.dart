import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:motion_engine/motion_engine.dart';

enum MotionExercisePosture { seated, standing }

/// The part of the body that does the work, for grouping exercises.
enum MotionBodyArea {
  arms('Arms'),
  upperBody('Upper body'),
  legs('Legs'),
  feet('Feet');

  const MotionBodyArea(this.label);

  final String label;
}

/// How much the camera can say about an exercise.
enum MotionCameraFeedback {
  compares('Counts reps and gives feedback'),
  approximate('Counts reps, with limited feedback'),
  none('Practice without the camera');

  const MotionCameraFeedback(this.label);

  final String label;
}

/// What an exercise needs besides the phone.
enum MotionEquipment {
  /// The person sits on it.
  chair('Chair', 'a stable chair'),

  /// The person stands and holds it.
  chairToHold('Chair for support', 'a stable chair'),
  support('Stable support', 'a stable support');

  const MotionEquipment(this.label, this.phrase);

  /// A short fact.
  final String label;

  /// What it is, inside a sentence.
  final String phrase;
}

enum MotionExerciseClinicalStatus { development, clinicianApproved }

/// A licensed reference video segment shown as the demonstration.
///
/// Only exercises that have a reviewed, linkable source carry one. A drawn
/// figure shows every exercise, so none of them depends on a video.
class MotionExerciseVideoSegment {
  const MotionExerciseVideoSegment({
    required this.segmentId,
    required this.videoId,
    required this.sourceTitle,
    required this.sourceAttribution,
    required this.sourceReviewDate,
    required this.startSeconds,
    required this.endSeconds,
    required this.demonstrationRepetitions,
  }) : assert(startSeconds >= 0),
       assert(endSeconds > startSeconds),
       assert(demonstrationRepetitions > 0),
       assert(sourceReviewDate.length == 10);

  final String segmentId;
  final String videoId;
  final String sourceTitle;
  final String sourceAttribution;
  final String sourceReviewDate;
  final int startSeconds;
  final int endSeconds;
  final int demonstrationRepetitions;

  int get demoDurationSeconds => endSeconds - startSeconds;

  String get demoTimeRangeLabel =>
      '${_formatTimestamp(startSeconds)}–${_formatTimestamp(endSeconds)}';

  Uri youtubeEmbedUri({bool demoOnly = false}) {
    return Uri.https(
      'www.youtube-nocookie.com',
      '/embed/$videoId',
      <String, String>{
        'playsinline': '1',
        'controls': '1',
        'rel': '0',
        if (demoOnly) 'start': '$startSeconds',
        if (demoOnly) 'end': '$endSeconds',
      },
    );
  }

  Uri youtubeWatchUri({bool demoOnly = false}) {
    return Uri.https('www.youtube.com', '/watch', <String, String>{
      'v': videoId,
      if (demoOnly) 't': '${startSeconds}s',
    });
  }
}

class MotionExerciseDefinition {
  const MotionExerciseDefinition({
    required this.exerciseId,
    required this.title,
    required this.start,
    required this.movement,
    required this.finish,
    required this.counts,
    required this.equipment,
    required this.goingOut,
    required this.comingBack,
    String? goingOutOther,
    this.viewNote,
    this.framing,
    required this.setupHint,
    required this.minimumRecordingRepetitions,
    required this.maximumRecordingRepetitions,
    required this.posture,
    required this.clinicalStatus,
    this.videoSegment,
  }) : goingOutOther = goingOutOther ?? goingOut,
       assert(minimumRecordingRepetitions > 0),
       assert(maximumRecordingRepetitions >= minimumRecordingRepetitions);

  /// Matches an `exerciseId` in the engine's [exerciseRegistry].
  final String exerciseId;
  final String title;

  /// The instruction in four parts, each in full sentences: the starting
  /// position, the movement, the way back, and what counts as one repetition.
  final String start, movement, finish, counts;

  final MotionEquipment equipment;

  /// What to do now, in a few words: on the way out, on the way out with the
  /// other side, and on the way back.
  final String goingOut, goingOutOther, comingBack;

  /// The caption of a figure that is not seen from the front, so that nobody
  /// turns away from the phone to copy it.
  final String? viewNote;

  /// What the camera has to see. Null when the camera never sees the exercise.
  final String? framing;

  /// How to place the phone and body so the exercise is measurable at all.
  final String setupHint;

  final int minimumRecordingRepetitions;
  final int maximumRecordingRepetitions;
  final MotionExercisePosture posture;
  final MotionExerciseClinicalStatus clinicalStatus;
  final MotionExerciseVideoSegment? videoSegment;

  /// The engine's declarative specification for this exercise. Throws if the
  /// catalog names an exercise the engine does not implement, which the
  /// catalog test asserts can never happen.
  ExerciseSpec get engineSpec => exerciseSpecById(exerciseId);

  /// Whether the camera can measure this exercise well enough to coach it.
  ///
  /// The others are offered without the camera and are left out of routines.
  /// They stay in the catalog, so earlier results keep their names.
  bool get isMeasurable => !_withoutCamera.contains(exerciseId);

  /// A public-domain clip of an instructor, or null when there is none.
  String? get demoVideoAsset => _instructorClips.containsKey(exerciseId)
      ? 'assets/motion/videos/$exerciseId.demo.mp4'
      : null;

  /// Whether the instructor in the clip holds weights.
  bool get instructorUsesWeights => _instructorClips[exerciseId] ?? false;

  /// The whole instruction, as the voice reads it.
  String get instructions => '$start $movement $finish $counts';

  String get recordingRepetitionLabel =>
      '$minimumRecordingRepetitions to $maximumRecordingRepetitions';

  /// The position, how much there is to do, and what it takes.
  List<String> get facts => <String>[postureLabel, ...rowFacts];

  /// The facts for a list that already says the position.
  List<String> get rowFacts => <String>[
    '$recordingRepetitionLabel repetitions',
    equipment.label,
  ];

  MotionCameraFeedback get cameraFeedback => !isMeasurable
      ? MotionCameraFeedback.none
      : hasMeasuredReference(exerciseId)
      ? MotionCameraFeedback.compares
      : MotionCameraFeedback.approximate;

  MotionBodyArea get bodyArea {
    final Set<int> active = activeLandmarks;
    // Wrists, knees, and foot tips, in this order, because a leg includes its
    // foot and the upper body has only shoulders and hips.
    return active.contains(15)
        ? MotionBodyArea.arms
        : active.contains(23) && active.contains(25)
        ? MotionBodyArea.legs
        : active.contains(31)
        ? MotionBodyArea.feet
        : MotionBodyArea.upperBody;
  }

  /// The name without its posture, for places that already say it.
  String get shortTitle => _shortTitles[exerciseId] ?? _earlierShortTitle;

  /// The title without its posture. Sessions stored under this name stay
  /// recognizable where the short title is another one now.
  String get _earlierShortTitle {
    final String name = title
        .replaceFirst(RegExp('^(Seated|Standing|Supported) '), '')
        .replaceFirst('bilateral ', '');
    return name[0].toUpperCase() + name.substring(1);
  }

  /// The landmarks of the limbs that do the work, for highlighting them.
  Set<int> get activeLandmarks => switch (exerciseId) {
    'seated_lateral_trunk_lean' ||
    'seated_upper_body_turn' => const <int>{11, 12, 23, 24},
    'seated_heel_raise' ||
    'seated_toe_lift' ||
    'standing_heel_raise' => const <int>{25, 26, 27, 28, 31, 32},
    'seated_bilateral_lateral_arm_raise' ||
    'seated_bilateral_forward_reach' ||
    'seated_bilateral_elbow_flexion' ||
    'seated_chest_press' => const <int>{11, 12, 13, 14, 15, 16},
    _ => const <int>{23, 24, 25, 26, 27, 28, 31, 32},
  };

  String get postureLabel => switch (posture) {
    _ when exerciseId == 'sit_to_stand' => 'Seated and standing',
    MotionExercisePosture.seated => 'Seated',
    MotionExercisePosture.standing => 'Standing',
  };
}

/// Short names that differ from the title without its posture. The titles stay
/// as they are, because stored sessions hold them.
const Map<String, String> _shortTitles = <String, String>{
  'seated_bilateral_lateral_arm_raise': 'Arm raises',
  'seated_bilateral_forward_reach': 'Forward reaches',
  'seated_alternating_march': 'Marching',
  'seated_lateral_trunk_lean': 'Side leans',
  'standing_hip_flexion': 'Knee raises',
  'standing_knee_flexion': 'Leg curls',
  'standing_side_leg_raise': 'Side leg raises',
};

/// The exercises that the camera does not coach.
const Set<String> _withoutCamera = <String>{
  // The pose model finds no repetitions in the reference video.
  'standing_heel_raise',
  // The pose model reads the raise at less than half its size. The coach would
  // ask people on one leg to lift higher than they should.
  'standing_side_leg_raise',
  // From the front a lifted thigh points at the camera, so the camera cannot
  // tell a march from someone who sits still.
  'seated_alternating_march',
  // The engine measures the foot against the floor and not against its resting
  // angle, so it counts only a very large lift.
  'seated_toe_lift',
};

/// Whether the reference movement of an exercise was measured from a person.
/// The other references come from a movement model, so a comparison with them
/// is approximate and gets no match score.
bool hasMeasuredReference(String exerciseId) => const <String>{
  'seated_bilateral_lateral_arm_raise',
  'seated_bilateral_forward_reach',
  'seated_bilateral_elbow_flexion',
  'sit_to_stand',
  'standing_hip_flexion',
  'standing_side_leg_raise',
}.contains(exerciseId);

/// The routine identifier of [exercise] when someone did it without the camera
/// and marked it as complete.
///
/// It differs from the one of a measured session, so the two stay apart in the
/// practice history. The server allows 32 characters for `motion:` and this
/// identifier together, and the exercise names are longer.
String manualExerciseId(MotionExerciseDefinition exercise) {
  final String digest = sha256
      .convert(utf8.encode(exercise.exerciseId))
      .toString();
  return '$_manualPrefix${digest.substring(0, 18)}';
}

const String _manualPrefix = 'manual:';

/// The exercise that a practice entry with [videoId] was marked complete for,
/// or null for a measured session, a routine, or a video.
MotionExerciseDefinition? manualExerciseFor(String videoId) =>
    _manualExercises[videoId];

/// Built once, because the history asks for each of its rows.
final Map<String, MotionExerciseDefinition> _manualExercises =
    <String, MotionExerciseDefinition>{
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
        'motion:${manualExerciseId(exercise)}': exercise,
    };

const MotionExerciseVideoSegment sitNFitArmRaiseSegment =
    MotionExerciseVideoSegment(
      segmentId: 'sit_n_fit_seated_arm_raise_32_55',
      videoId: 'AZV3_NfcpVs',
      sourceTitle: "Parkinson's Disease Exercises: Sit 'n' Fit",
      sourceAttribution: "Parkinson's Foundation (YouTube)",
      sourceReviewDate: '2026-07-19',
      startSeconds: 32,
      endSeconds: 55,
      demonstrationRepetitions: 3,
    );

const MotionExerciseDefinition seatedArmRaiseExercise =
    MotionExerciseDefinition(
      exerciseId: 'seated_bilateral_lateral_arm_raise',
      title: 'Seated bilateral arm raise',
      start: 'Sit facing the phone with your arms by your sides.',
      movement: 'Raise both arms out to your sides.',
      finish: 'Lower them back to your sides.',
      counts: 'One repetition is up and back down.',
      equipment: MotionEquipment.chair,
      goingOut: 'Raise your arms',
      comingBack: 'Lower your arms',
      framing: 'Keep your head, upper body, and both hands in view.',
      setupHint:
          'Sit far enough from the phone that both hands stay in view when '
          'your arms are raised.',
      minimumRecordingRepetitions: 3,
      maximumRecordingRepetitions: 5,
      posture: MotionExercisePosture.seated,
      clinicalStatus: MotionExerciseClinicalStatus.development,
      videoSegment: sitNFitArmRaiseSegment,
    );

const MotionExerciseDefinition seatedForwardReachExercise =
    MotionExerciseDefinition(
      exerciseId: 'seated_bilateral_forward_reach',
      title: 'Seated forward reach',
      start: 'Sit facing the phone with your arms by your sides.',
      movement: 'Reach both arms forward and up, toward shoulder height.',
      finish: 'Lower them back to your sides.',
      counts: 'One repetition is up and back down.',
      equipment: MotionEquipment.chair,
      goingOut: 'Reach forward',
      comingBack: 'Lower your arms',
      viewNote: 'Shown from the side. Face your phone.',
      framing: 'Keep your head, upper body, and both hands in view.',
      setupHint:
          'Leave enough space in front of you to keep both hands in view as '
          'you reach.',
      minimumRecordingRepetitions: 3,
      maximumRecordingRepetitions: 5,
      posture: MotionExercisePosture.seated,
      clinicalStatus: MotionExerciseClinicalStatus.development,
    );

const MotionExerciseDefinition
seatedElbowFlexionExercise = MotionExerciseDefinition(
  exerciseId: 'seated_bilateral_elbow_flexion',
  title: 'Seated elbow bends',
  start: 'Sit with your arms straight down by your sides.',
  movement:
      'Keep your upper arms still and bend both elbows to bring your hands up.',
  finish: 'Slowly lower your hands.',
  counts: 'One repetition is up and back down.',
  equipment: MotionEquipment.chair,
  goingOut: 'Bend your elbows',
  comingBack: 'Lower your hands',
  viewNote: 'Shown from the side. Face your phone.',
  framing: 'Keep your head, upper body, and both hands in view.',
  setupHint:
      'Keep your upper arms close to your body so the camera can see '
      'both elbows.',
  minimumRecordingRepetitions: 3,
  maximumRecordingRepetitions: 6,
  posture: MotionExercisePosture.seated,
  clinicalStatus: MotionExerciseClinicalStatus.development,
);

const MotionExerciseDefinition seatedAlternatingMarchExercise =
    MotionExerciseDefinition(
      exerciseId: 'seated_alternating_march',
      title: 'Seated march',
      start: 'Sit tall with both feet flat on the floor.',
      movement: 'Lift one knee, as if you were marching.',
      finish: 'Lower your foot to the floor, then lift the other knee.',
      counts: 'Each knee lift is one repetition.',
      equipment: MotionEquipment.chair,
      goingOut: 'Lift one knee',
      goingOutOther: 'Lift the other knee',
      comingBack: 'Lower your foot',
      viewNote: 'Shown from the side.',
      framing: 'Keep your head, hips, and both knees in view.',
      setupHint: 'Angle the phone so both knees stay in view while you march.',
      minimumRecordingRepetitions: 4,
      maximumRecordingRepetitions: 8,
      posture: MotionExercisePosture.seated,
      clinicalStatus: MotionExerciseClinicalStatus.development,
    );

const MotionExerciseDefinition sitToStandExercise = MotionExerciseDefinition(
  exerciseId: 'sit_to_stand',
  title: 'Sit to stand',
  start:
      'Sit near the front of a stable chair with your feet flat on the floor.',
  movement:
      'Lean forward slightly and stand up. Push off with your hands if you need to.',
  finish: 'Slowly sit back down.',
  counts: 'Standing up and sitting back down counts as one repetition.',
  equipment: MotionEquipment.chair,
  goingOut: 'Stand up',
  comingBack: 'Sit down slowly',
  viewNote: 'Shown from the side. Face your phone.',
  framing: 'Keep your head, knees, and both feet in view.',
  setupHint:
      'Use a stable chair, and place the phone far enough away that your '
      'head and feet stay in view when you stand.',
  minimumRecordingRepetitions: 3,
  maximumRecordingRepetitions: 5,
  posture: MotionExercisePosture.standing,
  clinicalStatus: MotionExerciseClinicalStatus.development,
);

const MotionExerciseDefinition seatedTrunkLeanExercise =
    MotionExerciseDefinition(
      exerciseId: 'seated_lateral_trunk_lean',
      title: 'Seated side lean',
      start:
          'Sit tall with both feet on the floor and your arms by your sides.',
      movement: 'Lean gently to one side.',
      finish: 'Come back upright, then lean to the other side.',
      counts: 'Each lean and return is one repetition.',
      equipment: MotionEquipment.chair,
      goingOut: 'Lean to one side',
      goingOutOther: 'Lean to the other side',
      comingBack: 'Come back upright',
      framing: 'Keep your head, shoulders, and hips in view.',
      setupHint:
          'Sit facing the phone directly so the camera can see you lean to '
          'each side.',
      minimumRecordingRepetitions: 4,
      maximumRecordingRepetitions: 8,
      posture: MotionExercisePosture.seated,
      clinicalStatus: MotionExerciseClinicalStatus.development,
    );

const MotionExerciseDefinition standingHipFlexionExercise =
    MotionExerciseDefinition(
      exerciseId: 'standing_hip_flexion',
      title: 'Standing knee raise',
      start: 'Stand beside a stable chair and hold its back.',
      movement: 'Lift one knee toward hip height.',
      finish: 'Lower your foot to the floor, then lift the other knee.',
      counts: 'Each knee lift is one repetition.',
      equipment: MotionEquipment.chairToHold,
      goingOut: 'Lift one knee',
      goingOutOther: 'Lift the other knee',
      comingBack: 'Lower your foot',
      viewNote: 'Shown from the side. Face your phone.',
      framing: 'Keep your head, hips, and both knees in view.',
      setupHint:
          'Stand beside a stable chair with the phone far enough back that '
          'your head and feet both stay in view.',
      minimumRecordingRepetitions: 4,
      maximumRecordingRepetitions: 8,
      posture: MotionExercisePosture.standing,
      clinicalStatus: MotionExerciseClinicalStatus.development,
    );

const MotionExerciseDefinition standingKneeFlexionExercise =
    MotionExerciseDefinition(
      exerciseId: 'standing_knee_flexion',
      title: 'Standing leg curl',
      start: 'Stand beside a stable chair and hold its back.',
      movement: 'Bend one knee, bringing your heel back and up.',
      finish: 'Lower your foot to the floor, then switch legs.',
      counts: 'Each leg counts as one repetition.',
      equipment: MotionEquipment.chairToHold,
      goingOut: 'Bring one heel back',
      goingOutOther: 'Bring the other heel back',
      comingBack: 'Lower your foot',
      viewNote: 'Shown from the side. Face your phone.',
      framing: 'Keep your head, knees, and both feet in view.',
      setupHint:
          'Stand facing the phone, holding a chair, with your whole body in '
          'view.',
      minimumRecordingRepetitions: 4,
      maximumRecordingRepetitions: 8,
      posture: MotionExercisePosture.standing,
      clinicalStatus: MotionExerciseClinicalStatus.development,
    );

const MotionExerciseDefinition standingSideLegRaiseExercise =
    MotionExerciseDefinition(
      exerciseId: 'standing_side_leg_raise',
      title: 'Standing side leg raise',
      start: 'Stand behind a stable chair and hold its back.',
      movement: 'Lift one leg out to the side, keeping the knee straight.',
      finish: 'Lower it beside the other leg, then switch legs.',
      counts: 'Each leg counts as one repetition.',
      equipment: MotionEquipment.chairToHold,
      goingOut: 'Lift one leg to the side',
      goingOutOther: 'Lift the other leg to the side',
      comingBack: 'Lower your leg',
      viewNote: 'Shown from behind.',
      setupHint:
          'Stand facing the phone, far enough back that your feet stay in '
          'view, with space on both sides for the raised leg.',
      minimumRecordingRepetitions: 4,
      maximumRecordingRepetitions: 8,
      posture: MotionExercisePosture.standing,
      clinicalStatus: MotionExerciseClinicalStatus.development,
    );

const MotionExerciseDefinition standingHeelRaiseExercise =
    MotionExerciseDefinition(
      exerciseId: 'standing_heel_raise',
      title: 'Standing heel raises',
      start: 'Stand with both feet flat and hold the back of a stable chair.',
      movement: 'Rise onto the balls of both feet.',
      finish: 'Slowly lower your heels.',
      counts: 'One repetition is up and back down.',
      equipment: MotionEquipment.chairToHold,
      goingOut: 'Lift your heels',
      comingBack: 'Lower your heels',
      viewNote: 'Shown from the side.',
      setupHint:
          'Stand facing the phone, and make sure the camera can see your '
          'feet.',
      minimumRecordingRepetitions: 3,
      maximumRecordingRepetitions: 8,
      posture: MotionExercisePosture.standing,
      clinicalStatus: MotionExerciseClinicalStatus.development,
    );

const seatedKneeExtensionExercise = MotionExerciseDefinition(
  exerciseId: "seated_knee_extension",
  title: "Seated knee extensions",
  start: 'Sit with both feet flat on the floor.',
  movement: 'Slowly straighten one knee, lifting your foot in front of you.',
  finish: 'Lower your foot to the floor, then switch legs.',
  counts: 'Straightening one knee counts as one repetition.',
  equipment: MotionEquipment.chair,
  goingOut: 'Straighten one knee',
  goingOutOther: 'Straighten the other knee',
  comingBack: 'Lower your foot',
  viewNote: 'Shown from the side.',
  framing: 'Keep your head, knees, and both feet in view.',
  setupHint: 'Angle the phone so both knees and feet stay visible.',
  minimumRecordingRepetitions: 4,
  maximumRecordingRepetitions: 6,
  posture: MotionExercisePosture.seated,
  clinicalStatus: MotionExerciseClinicalStatus.development,
);

const seatedHeelRaiseExercise = MotionExerciseDefinition(
  exerciseId: "seated_heel_raise",
  title: "Seated heel raises",
  start: 'Sit with both feet flat on the floor.',
  movement: 'Keep your toes down and lift both heels.',
  finish: 'Lower your heels to the floor.',
  counts: 'One repetition is up and back down.',
  equipment: MotionEquipment.chair,
  goingOut: 'Lift your heels',
  comingBack: 'Lower your heels',
  viewNote: 'Shown from the side.',
  framing: 'Keep your head, knees, and both feet in view, including your toes.',
  setupHint:
      'Sit with both feet flat. Keep the phone level and place it slightly '
      'to one side so both heels stay in view.',
  minimumRecordingRepetitions: 3,
  maximumRecordingRepetitions: 6,
  posture: MotionExercisePosture.seated,
  clinicalStatus: MotionExerciseClinicalStatus.development,
);

const seatedToeLiftExercise = MotionExerciseDefinition(
  exerciseId: "seated_toe_lift",
  title: "Seated toe lifts",
  start: 'Sit with both feet flat on the floor.',
  movement: 'Keep your heels down and lift the front of both feet.',
  finish: 'Lower your toes to the floor.',
  counts: 'One repetition is up and back down.',
  equipment: MotionEquipment.chair,
  goingOut: 'Lift your toes',
  comingBack: 'Lower your toes',
  viewNote: 'Shown from the side. Face your phone.',
  framing: 'Keep your head, knees, and both feet in view, including your toes.',
  setupHint:
      "Sit with both feet flat and place the phone so your toes and knees stay in view.",
  minimumRecordingRepetitions: 3,
  maximumRecordingRepetitions: 6,
  posture: MotionExercisePosture.seated,
  clinicalStatus: MotionExerciseClinicalStatus.development,
);

const seatedUpperBodyTurnExercise = MotionExerciseDefinition(
  exerciseId: "seated_upper_body_turn",
  title: "Seated upper-body turns",
  start:
      'Sit tall with both feet on the floor and your arms folded across your chest.',
  movement:
      'Turn your upper body gently to one side, keeping your hips facing forward.',
  finish: 'Turn back to the center, then to the other side.',
  counts: 'Each turn and return is one repetition.',
  equipment: MotionEquipment.chair,
  goingOut: 'Turn to one side',
  goingOutOther: 'Turn to the other side',
  comingBack: 'Turn back to center',
  viewNote: 'The circle shows the turn from above.',
  framing: 'Keep your head, shoulders, and hips in view.',
  setupHint:
      "Sit facing the phone with both hips and shoulders in view. Keep your feet supported.",
  minimumRecordingRepetitions: 4,
  maximumRecordingRepetitions: 6,
  posture: MotionExercisePosture.seated,
  clinicalStatus: MotionExerciseClinicalStatus.development,
);

const seatedChestPressExercise = MotionExerciseDefinition(
  exerciseId: "seated_chest_press",
  title: "Seated chest presses",
  start:
      'Sit tall with your elbows bent and your hands in front of your chest.',
  movement: 'Push both hands straight forward.',
  finish: 'Bend your elbows to bring your hands back to your chest.',
  counts: 'One repetition is forward and back.',
  equipment: MotionEquipment.chair,
  goingOut: 'Push your hands forward',
  comingBack: 'Bring your hands back',
  viewNote: 'Shown from the side.',
  framing: 'Keep your head, upper body, and both hands in view.',
  setupHint:
      "Angle the phone slightly so both elbows and hands stay in view as you reach.",
  minimumRecordingRepetitions: 3,
  maximumRecordingRepetitions: 5,
  posture: MotionExercisePosture.seated,
  clinicalStatus: MotionExerciseClinicalStatus.development,
);

const standingBackLegReachExercise = MotionExerciseDefinition(
  exerciseId: "standing_back_leg_reach",
  title: "Supported backward leg reaches",
  start: 'Stand tall and hold a stable support.',
  movement: 'Reach one leg a little way behind you.',
  finish: 'Bring it back beside the other leg, then switch legs.',
  counts: 'Each leg counts as one repetition.',
  equipment: MotionEquipment.support,
  goingOut: 'Reach one leg back',
  goingOutOther: 'Reach the other leg back',
  comingBack: 'Bring your leg in',
  viewNote: 'Shown from the side.',
  framing: 'Keep your head, knees, and both feet in view.',
  setupHint:
      "Face the phone at a slight angle. Leave space behind you and keep your legs in view.",
  minimumRecordingRepetitions: 4,
  maximumRecordingRepetitions: 6,
  posture: MotionExercisePosture.standing,
  clinicalStatus: MotionExerciseClinicalStatus.development,
);

const supportedShallowKneeBendExercise = MotionExerciseDefinition(
  exerciseId: "supported_shallow_knee_bend",
  title: "Supported shallow knee bends",
  start: 'Stand tall and hold a stable support.',
  movement: 'Bend both knees a little.',
  finish: 'Straighten your knees to stand tall again.',
  counts: 'One repetition is down and back up.',
  equipment: MotionEquipment.support,
  goingOut: 'Bend your knees a little',
  comingBack: 'Straighten up',
  viewNote: 'Shown from the side. Face your phone.',
  framing: 'Keep your head, knees, and both feet in view.',
  setupHint:
      "Keep both legs and feet in view. Position your support so it doesn't block the camera's view.",
  minimumRecordingRepetitions: 3,
  maximumRecordingRepetitions: 5,
  posture: MotionExercisePosture.standing,
  clinicalStatus: MotionExerciseClinicalStatus.development,
);

/// Every exercise the motion engine can measure, in a reasonable warm-up to
/// weight-bearing order.
const List<MotionExerciseDefinition> motionExerciseCatalog =
    <MotionExerciseDefinition>[
      seatedArmRaiseExercise,
      seatedForwardReachExercise,
      seatedElbowFlexionExercise,
      seatedTrunkLeanExercise,
      seatedAlternatingMarchExercise,
      seatedKneeExtensionExercise,
      seatedHeelRaiseExercise,
      seatedToeLiftExercise,
      seatedUpperBodyTurnExercise,
      seatedChestPressExercise,
      sitToStandExercise,
      standingHipFlexionExercise,
      standingKneeFlexionExercise,
      standingSideLegRaiseExercise,
      standingHeelRaiseExercise,
      standingBackLegReachExercise,
      supportedShallowKneeBendExercise,
    ];

/// The exercises with a clip of an instructor, and whether the instructor holds
/// weights in it. The clips are cut from the public-domain exercise program of
/// the NIA (see assets/motion/videos/SOURCES.md).
const Map<String, bool> _instructorClips = <String, bool>{
  'seated_bilateral_lateral_arm_raise': true,
  'seated_bilateral_forward_reach': true,
  'seated_bilateral_elbow_flexion': true,
  'sit_to_stand': false,
};

const String youTubeEmbeddedPlayerReferer = 'https://com.parkiwell.app';
const Map<String, String> youTubeEmbeddedPlayerHeaders = <String, String>{
  'Referer': youTubeEmbeddedPlayerReferer,
};

MotionExerciseDefinition? motionExerciseForVideo(String? videoId) {
  if (videoId == null) return null;
  for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
    if (exercise.videoSegment?.videoId == videoId) return exercise;
  }
  return null;
}

/// The exercises that the coach offers.
final List<MotionExerciseDefinition> measurableExercises =
    List<MotionExerciseDefinition>.unmodifiable(
      motionExerciseCatalog.where((exercise) => exercise.isMeasurable),
    );

/// The exercise with this id, or null when the catalog does not have it. A
/// record can come from a newer version of the app.
MotionExerciseDefinition? findMotionExercise(String? exerciseId) {
  for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
    if (exercise.exerciseId == exerciseId) return exercise;
  }
  return null;
}

/// The exercise with this id, for an id that comes from the app itself.
MotionExerciseDefinition motionExerciseById(String exerciseId) =>
    findMotionExercise(exerciseId) ??
    (throw ArgumentError('unknown catalog exercise: $exerciseId'));

/// Name of an exercise for display. One that the catalog does not have keeps a
/// readable form of its id.
String exerciseName(String exerciseId) =>
    findMotionExercise(exerciseId)?.shortTitle ??
    exerciseId.replaceAll('_', ' ');

/// Stored titles of Motion Coach sessions start with the feature name, in one
/// of two spellings.
final RegExp motionTitlePrefix = RegExp(
  '^Motion Coach: ',
  caseSensitive: false,
);

/// The title that history shows for a stored session [title]. An exercise has
/// the short name that Motion Coach uses for it.
String motionSessionTitle(String title) {
  final String name = title.replaceFirst(motionTitlePrefix, '');
  for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
    if (exercise.title == name || exercise._earlierShortTitle == name) {
      return exercise.shortTitle;
    }
  }
  return name;
}

String _formatTimestamp(int totalSeconds) {
  final int minutes = totalSeconds ~/ 60;
  final int seconds = totalSeconds.remainder(60);
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
