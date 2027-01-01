/// Fixed wording for engine codes, scores, and video problems.
///
/// Every user-visible sentence here corresponds to a machine-readable code
/// the engine emits. Unknown codes return null and render nothing: a new
/// engine code must be given reviewed copy before it can reach a person,
/// so no free-form or generated text can ever appear in feedback.
library;

import 'package:motion_engine/motion_engine.dart'
    show partsInViewOf, wordingFor;

import '../theme/app_icons.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart' show Fact;
import 'motion_coach_session.dart';
import 'motion_exercise_catalog.dart';
import 'motion_session_history.dart';
import 'motion_video_analyzer.dart';

/// Plain-language explanation of why a step or session was not measured.
String? reasonCodeLabel(String code) => switch (code) {
  'no_complete_reps' =>
    "Motion Coach couldn't count any completed repetitions of this exercise.",
  'low_coverage' || 'low_required_landmark_coverage' =>
    "The camera couldn't see enough of your body to measure this exercise.",
  'low_sampling_rate' =>
    "The phone couldn't process the video quickly enough to measure this "
        'exercise.',
  'pose_discontinuity' =>
    'Motion Coach lost track of your movements, so these repetitions '
        "weren't scored.",
  'bilateral_movement_required' =>
    'Motion Coach can only measure this exercise when both sides move '
        'together.',
  'incomplete_session_tracking' =>
    "Motion Coach couldn't track part of the session, so these results are "
        'approximate.',
  'symmetry_not_applicable' =>
    "This exercise doesn't compare your left and right sides.",
  'no_valid_side_features' =>
    "Motion Coach couldn't compare your left and right sides in this session.",
  'insufficient_reps_for_sequence' =>
    'Complete at least 3 repetitions to compare how your movement changes '
        'during the exercise.',
  'different_movement' =>
    "Motion Coach detected a movement that didn't match the selected "
        'exercise.',
  'uncertain_exercise' =>
    'Some repetitions may not have matched the selected exercise, so these '
        'results are approximate.',
  'single_rep' =>
    'Only 1 repetition was available for this comparison, so the results may '
        'not reflect your usual movement.',
  'partial_side_feature_coverage' =>
    'Some repetitions were measured on one side only.',
  'no_frames' => "The camera didn't provide any usable images.",
  _ => null,
};

/// What a live cue asked for, as a phrase that follows "try to".
String? cueLabel(String code) => switch (code) {
  'amplitude' => 'make the movement a little larger',
  'tempo' => 'keep a steady, comfortable pace',
  'slower_pace' => 'move at a slower pace',
  'smoothness' => 'keep the movement smooth',
  'symmetry' => 'move both sides about the same amount',
  'alternation' => 'switch sides',
  'return_to_start' => 'return to the starting position',
  'both_sides' => 'move both sides together',
  'side_lean' => 'keep your upper body upright',
  'straighter_elbows' => 'keep your arms a little straighter',
  'straighter_knee' => 'keep the lifted leg a little straighter',
  'smaller_range' => 'make the movement a little smaller',
  'different_movement' => 'follow the demonstration',
  'ready_to_start' => 'start when you are ready',
  _ => null,
};

/// The name of several repetitions, such as "arm raises".
String exercisePlural(String exerciseId) =>
    // A newer version of the app can have stored another exercise.
    findMotionExercise(exerciseId) == null
    ? 'this exercise'
    : wordingFor(exerciseId).plural;

/// The heading of a result: "1 repetition completed", "5 repetitions completed".
String repetitionsCompleted(int count) => count == 0
    ? 'No repetitions counted'
    : '${counted(count, 'repetition')} completed';

/// What the person did in one exercise of a routine: "5 repetitions", or "2 of 5
/// repetitions" when they did fewer than planned.
String repetitionsDone(MotionSessionStep step, MotionStepStatus? status) {
  final int done = step.completedRepetitions;
  final int planned = step.targetRepetitions;
  return done == 0
      ? repetitionsCompleted(0)
      : done < planned && status != MotionStepStatus.completed
      ? '$done of ${counted(planned, 'repetition')}'
      : counted(done, 'repetition');
}

/// How an exercise of a routine ended, for its row. An exercise that the person
/// ended has its count, which says enough.
String? stepStatusLabel(MotionStepStatus? status) => switch (status) {
  MotionStepStatus.completed => 'Completed',
  MotionStepStatus.timeLimit => 'Time limit reached',
  MotionStepStatus.skipped => 'Skipped',
  MotionStepStatus.notStarted => 'Not started',
  MotionStepStatus.endedEarly || null => null,
};

/// Why [count] counted repetitions were not measured. [evidence] holds the
/// counts behind the report's own list of what it left out.
String leftOutReason(Map<String, num> evidence, {required int count}) {
  final bool one = count == 1;
  final String rest = one ? 'the other one' : 'the others';
  final String first = one ? 'The other one' : 'The others';
  bool has(String code) => evidence.containsKey('${code}_count');
  return has('tracking_gap')
      ? 'Motion Coach lost track of you during $rest.'
      : has('recording_edge')
      ? 'The camera started or stopped during $rest.'
      : has('one_side_only')
      ? '$first ${one ? 'was' : 'were'} performed mostly on one side.'
      : has('too_quick')
      ? '$first ${one ? 'was' : 'were'} too fast to measure.'
      : has('too_slow')
      ? '$first took too long to measure.'
      : has('different_movement')
      ? "$first didn't match the selected exercise."
      : evidence.containsKey('coverage_percent')
      ? 'You were out of view for part of the time.'
      : "The camera couldn't see $rest clearly enough.";
}

/// Why [hidden] repetitions out of [counted] have no comparison. They count all
/// the same. [part] is what the camera missed, such as "your left hand".
String uncomparedText({
  required int hidden,
  required int counted,
  String? part,
}) {
  final String view =
      "but the camera couldn't see ${part ?? 'you'} well enough to measure";
  return counted == 1
      ? 'Your repetition was counted, $view it.'
      : 'All $counted repetitions were counted, $view '
            '${hidden == counted ? 'them' : '$hidden of them'}.';
}

/// How the range of motion compares with the person's own earlier sessions.
/// [exercise] is a name such as "arm raises".
String rangeChangeText(RangeComparison change, {required String exercise}) {
  final String earlier = change.sessions == 1
      ? 'your last session of $exercise'
      : 'your last ${change.sessions} sessions of $exercise';
  return switch (change.change) {
    RangeChange.similar =>
      'Your range of motion was about the same as in $earlier.',
    RangeChange.larger =>
      'Your range of motion was larger than in $earlier. This can vary from '
          'day to day.',
    RangeChange.smaller =>
      'Your range of motion was smaller than in $earlier. This can vary from '
          'day to day.',
  };
}

/// What the report of [record] suggested for the next time, such as "If it feels
/// comfortable, raise your arms a little higher before lowering them." Null
/// without a report or a suggestion.
String? suggestionOf(MotionSessionRecord record) =>
    record.report?.suggestion?.tip;

/// Headline and next step when a video cannot be checked.
///
/// [recorded] is true for a recording the coach just made, where choosing
/// another video is no help. [deletesVideo] is true for any recording that is
/// deleted with the page, where the file of the person is not the subject.
({String title, String body}) videoFailureCopy(
  MotionVideoFailure failure, {
  required MotionExerciseDefinition exercise,
  required bool recorded,
  bool deletesVideo = false,
}) => switch (failure) {
  MotionVideoFailure.unreadableFile => (
    title: recorded
        ? "Couldn't open the recording"
        : "Couldn't open this video",
    body: recorded
        ? 'The recording may not have been saved completely. Check that your '
              'device has free storage, then practice again.'
        : 'The file may be damaged or in an unsupported format. Choose '
              'another video.',
  ),
  MotionVideoFailure.noVideoTrack => (
    title: recorded ? 'The recording has no video' : 'This file has no video',
    body: recorded
        ? 'No video was saved. Practice again to make a new recording.'
        : 'Choose a video that shows you doing the exercise.',
  ),
  MotionVideoFailure.tooShort => (
    title: recorded ? 'The recording is too short' : 'This video is too short',
    body:
        'The video must be at least 3 seconds long. A video with 3 or more '
        'repetitions gives more useful results.',
  ),
  MotionVideoFailure.noPersonFound => (
    title:
        "Motion Coach couldn't detect anyone in "
        '${recorded ? 'the recording' : 'this video'}',
    body: recorded
        ? 'Practice again with ${partsInView(exercise)} in view.'
        : 'Choose a video that clearly shows ${partsInView(exercise)}.',
  ),
  MotionVideoFailure.modelFailed || MotionVideoFailure.cancelled => (
    title: failure == MotionVideoFailure.cancelled
        ? 'The analysis was canceled'
        : "The analysis didn't finish",
    body: recorded
        ? 'Your recording is still available, so you can try again.'
        : deletesVideo
        ? 'Your recording is still available. Try again, or choose another '
              'video.'
        : 'Your original video is unchanged. Try again, or choose another '
              'video.',
  ),
};

/// What the camera has to see for [exercise], such as "your head, upper body,
/// and both hands". It fits "Keep ... in view."
String partsInView(MotionExerciseDefinition exercise) =>
    partsInViewOf(exercise.exerciseId);

/// The part of the body that the camera missed, as the object of a sentence.
String missedPart(MotionBodyPart part) => switch (part) {
  MotionBodyPart.head => 'your face',
  MotionBodyPart.shoulders => 'your shoulders',
  MotionBodyPart.elbows => 'both elbows',
  MotionBodyPart.hands => 'both hands',
  MotionBodyPart.hips => 'your hips',
  MotionBodyPart.knees => 'both knees',
  MotionBodyPart.feet => 'both feet',
};

Set<MotionBodyPart> _neededParts(MotionExerciseDefinition exercise) =>
    <MotionBodyPart>{
      for (final int index in framingLandmarksFor(exercise.engineSpec))
        MotionBodyPart.ofLandmark(index),
    };

/// Calculated for the front cameras of common phones: raised arms fit into the
/// picture from about 2.1 meters, and beyond about 2.7 meters the coach asks to
/// come closer.
const String _phoneDistance = 'about 8 feet (2.5 meters) away';

/// Where to put the phone for [exercise]. The parts that have to be in view
/// follow in a sentence of their own.
String phonePlace(MotionExerciseDefinition exercise) =>
    switch (exercise.bodyArea) {
      MotionBodyArea.arms || MotionBodyArea.upperBody =>
        'Place your phone $_phoneDistance, at about chest height.',
      MotionBodyArea.legs => 'Place your phone $_phoneDistance.',
      MotionBodyArea.feet => 'Place your phone low, near the floor.',
    };

/// What to prepare for a routine of [exercises]: what it takes, and what the
/// camera has to see in all of them.
List<Fact> routineSetup(Iterable<MotionExerciseDefinition> exercises) {
  final bool includesStanding = exercises.any(
    (MotionExerciseDefinition exercise) =>
        exercise.posture == MotionExercisePosture.standing,
  );
  final bool movesArms = exercises.any(
    (MotionExerciseDefinition exercise) =>
        exercise.bodyArea == MotionBodyArea.arms,
  );
  // A chair is the more specific need where both would do.
  final String equipment = exercises
      .map((MotionExerciseDefinition exercise) => exercise.equipment)
      .reduce(
        (MotionEquipment a, MotionEquipment b) =>
            a == MotionEquipment.support ? b : a,
      )
      .phrase;
  final Set<MotionBodyPart> parts = exercises.expand(_neededParts).toSet();
  final String lowest = parts.contains(MotionBodyPart.feet)
      ? 'both feet'
      : parts.contains(MotionBodyPart.knees)
      ? 'both knees'
      : 'hips';
  final String view = parts.contains(MotionBodyPart.hands)
      ? 'head, both hands, and $lowest'
      : 'head and $lowest';
  return <Fact>[
    includesStanding
        ? (
            AppIcons.standing,
            'This routine includes standing. Use $equipment with space around '
                'it, and keep a hand near it when you stand.',
          )
        : (
            AppIcons.seated,
            "You'll stay seated. Use $equipment"
                '${movesArms ? ' with room to move your arms' : ''}.',
          ),
    (AppIcons.phone, 'Place your phone $_phoneDistance.'),
    (AppIcons.inView, 'The camera should see your $view.'),
  ];
}

/// How to fix the most common framing problem of a video, or null when the
/// framing was fine.
String? framingAdvice(
  MotionFramingStatus? status,
  MotionExerciseDefinition exercise,
) => switch (status) {
  MotionFramingStatus.showMoreBody =>
    'Part of your body was out of view. Move the phone farther away until the '
        'camera can see ${partsInView(exercise)}.',
  MotionFramingStatus.showLowerBody
      when exercise.bodyArea == MotionBodyArea.feet =>
    'Your legs and feet were out of view. Tilt the phone down slightly.',
  MotionFramingStatus.showLowerBody =>
    'Your legs and feet were out of view. Move the phone farther away, or '
        'tilt it down slightly.',
  MotionFramingStatus.moveCloser =>
    'You were far from the camera. Move the phone closer, and keep '
        '${partsInView(exercise)} in view.',
  MotionFramingStatus.multiplePeople =>
    'Someone else appeared in the video. If someone is helping you, ask them '
        'to stand beside you. Otherwise, try to be the only person in view.',
  MotionFramingStatus.lookingForPerson =>
    "The camera couldn't see you clearly for much of the video. Try again with "
        'more light in front of you.',
  MotionFramingStatus.ready || null => null,
};
