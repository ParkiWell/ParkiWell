/// Fixed wording for engine codes, scores, and video problems.
///
/// Every user-visible sentence here corresponds to a machine-readable code
/// the engine emits. Unknown codes return null and render nothing: a new
/// engine code must be given reviewed copy before it can reach a person,
/// so no free-form or generated text can ever appear in feedback.
library;

import 'motion_coach_session.dart';
import 'motion_exercise_catalog.dart';
import 'motion_session_history.dart';
import 'motion_video_analyzer.dart';

/// Plain-language explanation of why a step or session was not measured.
String? reasonCodeLabel(String code) => switch (code) {
  'no_complete_reps' => 'No complete repetitions were found for this exercise.',
  'low_coverage' =>
    'Not enough of your body was in view to measure this exercise.',
  'low_required_landmark_coverage' =>
    'Not enough of your body was in view to measure this exercise.',
  'low_sampling_rate' =>
    "The phone couldn't process the video quickly enough to measure this "
        'exercise.',
  'pose_discontinuity' =>
    'Body tracking was interrupted, so these repetitions were not scored.',
  'bilateral_movement_required' =>
    'This exercise is measured only when both sides move together.',
  'incomplete_session_tracking' =>
    'Part of the session could not be tracked, so these results are '
        'approximate.',
  'symmetry_not_applicable' =>
    'The left and right sides are not compared for this exercise.',
  'no_valid_side_features' =>
    'The left and right sides could not be compared in this session.',
  'insufficient_reps_for_sequence' =>
    'At least 3 repetitions are needed to compare the first with the last.',
  'different_movement' => 'The movement looked like a different exercise.',
  'uncertain_exercise' =>
    'Some repetitions may have been a different exercise, so these results '
        'are approximate.',
  'single_rep' =>
    'Only 1 repetition was measured, so these results are approximate.',
  'partial_side_feature_coverage' =>
    'Some repetitions were measured on one side only.',
  'no_frames' => 'The camera did not provide any usable images.',
  _ => null,
};

/// What a live cue asked for, as a phrase that follows "try to".
String? cueLabel(String code) => switch (code) {
  'amplitude' => 'use a slightly larger range of motion',
  'tempo' => 'keep a steady, comfortable pace',
  'slower_pace' => 'move at a slower pace',
  'smoothness' => 'keep the movement smooth',
  'symmetry' => 'move both sides through a similar range',
  'alternation' => 'switch sides',
  'return_to_start' => 'return to the starting position',
  'both_sides' => 'move both sides together',
  'side_lean' => 'keep your upper body upright',
  'straighter_elbows' => 'keep your arms slightly straighter',
  'straighter_knee' => 'keep the lifted leg slightly straighter',
  'smaller_range' => 'use a slightly smaller range of motion',
  'different_movement' => 'follow the guide',
  'ready_to_start' => 'start when you are ready',
  _ => null,
};

/// What the person did in one exercise: "5 repetitions", or "2 of 5
/// repetitions" when they did fewer than planned.
String repetitionsDone(MotionSessionStep step, MotionStepStatus? status) {
  final int done = step.completedRepetitions;
  final int planned = step.targetRepetitions;
  return done < planned && status != MotionStepStatus.completed
      ? '$done of $planned ${planned == 1 ? 'repetition' : 'repetitions'}'
      : '$done ${done == 1 ? 'repetition' : 'repetitions'}';
}

/// How an exercise of a routine ended, for its row.
String? stepStatusLabel(MotionStepStatus? status) => switch (status) {
  MotionStepStatus.completed => 'Done',
  MotionStepStatus.endedEarly => 'Ended early',
  MotionStepStatus.timeLimit => 'Time limit reached',
  MotionStepStatus.skipped => 'Skipped',
  MotionStepStatus.notStarted => 'Not started',
  null => null,
};

/// Why a single exercise has fewer repetitions than planned, or null when it
/// was completed.
String? shortfallText(MotionStepStatus? status) => switch (status) {
  MotionStepStatus.endedEarly => 'You ended this exercise early.',
  MotionStepStatus.timeLimit => 'The time limit for this exercise was reached.',
  _ => null,
};

/// Why [count] counted repetitions were not measured. [evidence] holds the
/// counts behind the report's own list of what it left out.
String leftOutReason(Map<String, num> evidence, {required int count}) {
  final bool one = count == 1;
  final String rest = one ? 'the other one' : 'the others';
  final String first = one ? 'The other one' : 'The others';
  bool has(String code) => evidence.containsKey('${code}_count');
  return has('tracking_gap')
      ? 'Tracking was interrupted during $rest.'
      : has('recording_edge')
      ? 'The recording started or stopped during $rest.'
      : has('one_side_only')
      ? 'Most of the movement in $rest was on one side.'
      : has('too_quick')
      ? '$first ${one ? 'was' : 'were'} too fast to measure.'
      : has('too_slow')
      ? '$first took too long to measure.'
      : has('different_movement')
      ? '$first looked like a different movement.'
      : evidence.containsKey('coverage_percent')
      ? 'You were out of view during part of the recording.'
      : 'The recording did not show $rest clearly enough.';
}

/// How the range of motion compares with the person's own earlier sessions.
/// [exercise] is "this exercise" or a name such as "arm raises".
String rangeChangeText(RangeComparison change, {required String exercise}) {
  final String earlier = change.sessions == 1
      ? 'your last session of $exercise'
      : 'your last ${change.sessions} sessions of $exercise';
  return switch (change.change) {
    RangeChange.similar => 'Your range of motion was similar to $earlier.',
    RangeChange.larger => 'Your range of motion was larger than in $earlier.',
    RangeChange.smaller =>
      'In this session, your range of motion was smaller than in $earlier.',
  };
}

/// Headline and next step when a video cannot be checked.
///
/// [recorded] is true for a recording the coach just made, where choosing
/// another video is no help. [deletesVideo] is true for any recording that is
/// deleted with the page, where the file of the person is not the subject.
({String title, String body}) videoFailureCopy(
  MotionVideoFailure failure, {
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
    title: 'No person was found in the video',
    body: recorded
        ? 'Practice again with your whole body in view.'
        : 'Choose a video that shows your whole body.',
  ),
  MotionVideoFailure.modelFailed || MotionVideoFailure.cancelled => (
    title: failure == MotionVideoFailure.cancelled
        ? 'The analysis was canceled'
        : 'The analysis did not finish',
    body: recorded
        ? 'Your recording is still available, so you can try again.'
        : deletesVideo
        ? 'Your recording is still available. Try again, or choose another '
              'video.'
        : 'Your video was not changed. Try again, or choose another video.',
  ),
};

/// What the camera has to see for [exercise], such as "head to hips, with both
/// hands".
String partsInView(MotionExerciseDefinition exercise) {
  final Set<MotionBodyPart> parts = _neededParts(exercise);
  final String lowest = parts.contains(MotionBodyPart.feet)
      ? 'feet'
      : parts.contains(MotionBodyPart.knees)
      ? 'knees'
      : 'hips';
  return parts.contains(MotionBodyPart.hands)
      ? 'head to $lowest, with both hands'
      : 'head to $lowest';
}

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
String routineSetup(Iterable<MotionExerciseDefinition> exercises) {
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
  return includesStanding
      ? 'This routine includes standing. Use $equipment with space around it, '
            'and keep a hand near it when you stand. Place your phone '
            '$_phoneDistance, where the camera can see your $view.'
      : "You'll stay seated for this routine. Use $equipment"
            '${movesArms ? ' with room to move your arms' : ''}. Place your '
            'phone $_phoneDistance, where the camera can see your $view.';
}

/// How to fix the most common framing problem of a video, or null when the
/// framing was fine.
String? framingAdvice(MotionFramingStatus? status) => switch (status) {
  MotionFramingStatus.showMoreBody =>
    'Part of your body was out of view. Move the phone farther away until '
        'your head, hands, and hips are in view.',
  MotionFramingStatus.showLowerBody =>
    'Your legs and feet were out of view. Move the phone farther away, or '
        'tilt it down slightly.',
  MotionFramingStatus.moveCloser =>
    'You were far from the camera. Move the phone closer, and keep your whole '
        'body in view.',
  MotionFramingStatus.multiplePeople =>
    "Another person appeared in the video. Make sure you're the only person "
        'in view.',
  MotionFramingStatus.lookingForPerson =>
    "The camera couldn't see you clearly for much of the video. Try again with "
        'more light in front of you.',
  MotionFramingStatus.ready || null => null,
};
