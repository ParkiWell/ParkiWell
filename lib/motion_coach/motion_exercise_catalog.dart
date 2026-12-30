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
  compares('Counts and compares'),
  approximate('Counts, approximate feedback'),
  none('Without the camera');

  const MotionCameraFeedback(this.label);

  final String label;
}

enum MotionExerciseClinicalStatus { development, clinicianApproved }

/// A licensed reference video segment shown as the demonstration.
///
/// Only exercises that have a reviewed, linkable source carry one. The rest
/// are demonstrated by the engine's own stick-figure reference loop, which
/// avoids taking a content dependency on a third-party video per exercise.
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
    required this.instructions,
    required this.setupHint,
    required this.minimumRecordingRepetitions,
    required this.maximumRecordingRepetitions,
    required this.posture,
    required this.clinicalStatus,
    this.videoSegment,
  }) : assert(minimumRecordingRepetitions > 0),
       assert(maximumRecordingRepetitions >= minimumRecordingRepetitions);

  /// Matches an `exerciseId` in the engine's [exerciseRegistry].
  final String exerciseId;
  final String title;

  /// What the person should do, phrased for the capture screen.
  final String instructions;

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
  /// The pose model finds no repetitions in the reference video of the heel
  /// raise and reads the side leg raise at less than half its size. The coach
  /// would then ask people on one leg to lift higher than they should. Both
  /// stay in the catalog, so earlier results keep their names.
  bool get isMeasurable =>
      exerciseId != 'standing_heel_raise' &&
      exerciseId != 'standing_side_leg_raise';

  /// Bundled public-domain demonstration clip, or null for exercises whose
  /// demonstration is the animated guide. The set is compile-time because
  /// the clips ship as assets.
  String? get demoVideoAsset => _bundledDemoVideoIds.contains(exerciseId)
      ? 'assets/motion/videos/$exerciseId.demo.mp4'
      : null;

  String get recordingRepetitionLabel =>
      '$minimumRecordingRepetitions to $maximumRecordingRepetitions';

  /// How much there is to do and in which position, as short facts.
  List<String> get facts => <String>[
    '$recordingRepetitionLabel repetitions',
    postureLabel,
  ];

  /// The facts for a list that already says the position.
  List<String> get rowFacts => <String>[
    '$recordingRepetitionLabel repetitions',
    equipmentLabel,
  ];

  bool get _usesSupport => instructions.contains('stable support');

  /// What the instructions ask the person to sit on or to hold.
  String get equipment => _usesSupport ? 'a stable support' : 'a stable chair';

  /// The same as a short fact.
  String get equipmentLabel => _usesSupport
      ? 'Support to hold'
      : posture == MotionExercisePosture.seated || exerciseId == 'sit_to_stand'
      ? 'Chair'
      : 'Chair to hold';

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
      instructions:
          'Sit facing the phone. Raise both arms out to your sides within a '
          'comfortable range of motion.',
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
      instructions:
          'Sit facing the phone and reach both arms forward and up, then '
          'lower them with control.',
      setupHint:
          'Leave enough space in front of you to keep both hands in view as '
          'you reach.',
      minimumRecordingRepetitions: 3,
      maximumRecordingRepetitions: 5,
      posture: MotionExercisePosture.seated,
      clinicalStatus: MotionExerciseClinicalStatus.development,
    );

const MotionExerciseDefinition seatedElbowFlexionExercise =
    MotionExerciseDefinition(
      exerciseId: 'seated_bilateral_elbow_flexion',
      title: 'Seated elbow bends',
      instructions:
          'With your arms at your sides, bend both elbows to bring your '
          'hands up, then lower them.',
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
      instructions:
          'Sitting tall, lift one knee at a time as if marching, '
          'alternating sides.',
      setupHint: 'Angle the phone so both knees stay in view while you march.',
      minimumRecordingRepetitions: 4,
      maximumRecordingRepetitions: 8,
      posture: MotionExercisePosture.seated,
      clinicalStatus: MotionExerciseClinicalStatus.development,
    );

const MotionExerciseDefinition sitToStandExercise = MotionExerciseDefinition(
  exerciseId: 'sit_to_stand',
  title: 'Sit to stand',
  instructions:
      'From sitting, stand up fully, then lower yourself back down with '
      'control.',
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
      instructions:
          'Sitting tall, lean gently to one side, return upright, then lean '
          'to the other side.',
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
      instructions:
          'Holding a stable chair, lift one knee toward hip height, lower '
          'it, then lift the other.',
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
      instructions:
          'Holding a stable chair, bend one knee to bring your heel toward '
          'your seat, lower it, then switch legs.',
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
      instructions:
          'Holding a stable chair, lift one leg out to the side with the '
          'knee straight, lower it, then switch legs.',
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
      instructions:
          'Holding a stable chair, rise slowly onto the balls of both feet, '
          'then lower your heels with control.',
      setupHint:
          'Stand facing the phone and make sure your feet are clearly '
          'visible in the frame.',
      minimumRecordingRepetitions: 3,
      maximumRecordingRepetitions: 8,
      posture: MotionExercisePosture.standing,
      clinicalStatus: MotionExerciseClinicalStatus.development,
    );

const seatedKneeExtensionExercise = MotionExerciseDefinition(
  exerciseId: "seated_knee_extension",
  title: "Seated knee extensions",
  instructions: "Straighten one leg comfortably, lower it, then switch legs.",
  setupHint:
      "Sit near the front of a stable chair. Angle the phone so both knees and feet stay visible.",
  minimumRecordingRepetitions: 4,
  maximumRecordingRepetitions: 6,
  posture: MotionExercisePosture.seated,
  clinicalStatus: MotionExerciseClinicalStatus.development,
);

const seatedHeelRaiseExercise = MotionExerciseDefinition(
  exerciseId: "seated_heel_raise",
  title: "Seated heel raises",
  instructions: "Keep your toes down. Lift both heels, then lower them.",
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
  instructions:
      "Keep your heels down. Lift the toes of both feet, then lower them.",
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
  instructions:
      "Turn your shoulders gently, come back to center, then try the other side.",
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
  instructions:
      "Start with bent elbows. Reach both hands forward, then bring them back.",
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
  instructions:
      "Hold a stable support. Reach one leg slightly behind you, return, then switch.",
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
  instructions:
      "Hold a stable support. Bend both knees a little, then straighten.",
  setupHint:
      "Keep both legs and feet in view. Place support where it will not block the camera.",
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

/// Exercises with a bundled demonstration clip cut from the public-domain
/// NIA exercise program (see assets/motion/videos/SOURCES.md). The seated
/// march and side lean have no matching public-domain footage and keep the
/// animated guide.
const Set<String> _bundledDemoVideoIds = <String>{
  'seated_bilateral_lateral_arm_raise',
  'seated_bilateral_forward_reach',
  'seated_bilateral_elbow_flexion',
  'sit_to_stand',
  'standing_hip_flexion',
  'standing_knee_flexion',
  'standing_side_leg_raise',
  'standing_heel_raise',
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
