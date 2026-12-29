/// Fixed wording for engine codes, scores, and video problems.
///
/// Every user-visible sentence here corresponds to a machine-readable code
/// the engine emits. Unknown codes return null and render nothing: a new
/// engine code must be given reviewed copy before it can reach a person,
/// so no free-form or generated text can ever appear in feedback.
library;

import 'motion_coach_session.dart';
import 'motion_video_analyzer.dart';

/// Plain-language explanation of why a step or session was not measured.
String? reasonCodeLabel(String code) => switch (code) {
  'no_complete_reps' =>
    'No complete movements were detected for this exercise.',
  'low_coverage' =>
    'The camera could not see enough of your body to measure this.',
  'low_required_landmark_coverage' =>
    'The camera could not see enough of your body to measure this.',
  'low_sampling_rate' =>
    'The camera could not keep up. Closing other apps may help.',
  'pose_discontinuity' =>
    'Tracking jumped mid-session, so these movements were not scored.',
  'bilateral_movement_required' =>
    'This exercise is measured only when both sides move together.',
  'incomplete_session_tracking' =>
    'Part of the session could not be tracked, so treat this as a rough '
        'reading.',
  'symmetry_not_applicable' =>
    'Side-to-side balance is not measured for this exercise.',
  'no_valid_side_features' =>
    'Left and right sides could not be told apart this session.',
  'insufficient_reps_for_sequence' =>
    'At least three movements are needed to compare the first with the last.',
  'different_movement' => 'The movement looked like a different exercise.',
  'uncertain_exercise' =>
    'Some movements did not clearly look like this exercise, so treat this '
        'as a rough reading.',
  'single_rep' => 'Only one movement was measured, so ranges are rough.',
  'partial_side_feature_coverage' =>
    'Some movements were measured on one side only.',
  'no_frames' => 'The camera produced no usable frames.',
  _ => null,
};

/// Short label for a live-cue code, used in "most frequent guidance" lines.
String? cueLabel(String code) => switch (code) {
  'amplitude' => 'make the movement a little larger',
  'tempo' => 'keep a steady, comfortable pace',
  'slower_pace' => 'try a slower pace',
  'smoothness' => 'keep the movement smooth and controlled',
  'symmetry' => 'make both sides a similar size',
  'alternation' => 'switch sides',
  'return_to_start' => 'return to the starting position',
  'both_sides' => 'move both sides together',
  'side_lean' => 'keep your upper body upright',
  'straighter_elbows' => 'let your arms be a little longer',
  'straighter_knee' => 'keep the lifted leg a little longer',
  'smaller_range' => 'make the movement a little smaller',
  'different_movement' => 'check the movement against the guide',
  'ready_to_start' => 'start when you are ready',
  'positive' => 'nice movement',
  _ => null,
};

/// What a score from 0 to 100 says, in plain words.
String scoreMeaning(double score) => switch (score) {
  >= 88 => 'Very close to the guide',
  >= 75 => 'Close to the guide',
  >= 50 => 'Partway to the guide',
  _ => 'A start to build on',
};

/// Headline and next step when a video cannot be checked.
///
/// [recorded] is true for a recording the coach just made, where choosing
/// another video is no help.
({String title, String body}) videoFailureCopy(
  MotionVideoFailure failure, {
  required bool recorded,
}) => switch (failure) {
  MotionVideoFailure.unreadableFile => (
    title: recorded
        ? 'The recording could not be opened'
        : 'This video could not be opened',
    body: recorded
        ? 'It may not have finished saving. Check that the phone has free '
              'space, then practice again.'
        : 'It may be damaged or in a format this phone cannot read. Another '
              'video should work.',
  ),
  MotionVideoFailure.noVideoTrack => (
    title: 'There is no picture in this file',
    body: recorded
        ? 'The camera saved no picture. Practice again to make a new '
              'recording.'
        : 'The file has only sound. Choose one that shows you moving.',
  ),
  MotionVideoFailure.tooShort => (
    title: recorded ? 'That was very short' : 'This video is very short',
    body:
        'The coach needs at least 3 seconds, and three or more repetitions '
        'give better feedback.',
  ),
  MotionVideoFailure.noPersonFound => (
    title: 'We could not find anyone in the picture',
    body:
        'Your whole body needs to be in view, with light in front of you and '
        'the phone standing still.',
  ),
  MotionVideoFailure.modelFailed || MotionVideoFailure.cancelled => (
    title: 'The check stopped early',
    body:
        'The phone could not finish looking at the video. Close other apps, '
        'then try again.',
  ),
};

/// How to fix the most common framing problem of a video, or null when the
/// framing was fine.
String? framingAdvice(MotionFramingStatus? status) => switch (status) {
  MotionFramingStatus.showMoreBody =>
    'Part of your body was outside the picture. Move the phone back until '
        'your head, hands, and hips all fit.',
  MotionFramingStatus.showLowerBody =>
    'Your legs and feet were outside the picture. Move the phone back, or '
        'tilt it down a little.',
  MotionFramingStatus.moveCloser =>
    'You were small in the picture. Bring the phone a little closer, and '
        'keep your whole body in view.',
  MotionFramingStatus.multiplePeople =>
    'Someone else was in the picture. Record with only you in view.',
  MotionFramingStatus.lookingForPerson =>
    'You were hard to see for much of the video. More light in front of you '
        'usually helps.',
  MotionFramingStatus.ready || null => null,
};
