import '../theme/app_icons.dart';
import 'motion_coach_session.dart';
import 'motion_exercise_catalog.dart';
import 'motion_routine_controller.dart';
import 'motion_session_cue.dart';

/// What to do next so that the coach can see enough, one step at a time.
///
/// The sentence is spoken as well. [isAway] says that the session has paused
/// because nobody was in view. No sentence asks for a step backward, which makes
/// a fall more likely.
MotionMessage framingMessage(
  MotionRoutineController controller,
  MotionExerciseDefinition exercise, {
  bool midMovement = false,
  bool isAway = false,
}) {
  if (isAway &&
      controller.framingStatus == MotionFramingStatus.lookingForPerson) {
    return const MotionMessage(
      tone: MotionMessageTone.lost,
      icon: AppIcons.pause,
      words: 'Paused',
      text: 'Come back into view to continue.',
      spoken: 'Paused. Come back into view to continue.',
    );
  }
  final bool seated = exercise.posture == MotionExercisePosture.seated;
  final MotionBodyPart? hidden = controller.hiddenPart;
  final String text = switch (controller.framingStatus) {
    MotionFramingStatus.lookingForPerson =>
      midMovement
          ? 'Come back into view'
          : seated
          ? 'Sit where the camera can see you'
          : 'Stand where the camera can see you',
    MotionFramingStatus.multiplePeople => 'Stay in the middle',
    MotionFramingStatus.showMoreBody || MotionFramingStatus.showLowerBody =>
      controller.isHiddenPartUnclear
          ? "The camera can't see your ${_name(hidden)} clearly"
          // More distance would make the feet too small to measure.
          : exercise.engineSpec.requiredLandmarks.contains('left_hip')
          ? 'Move farther from the phone to show your ${_name(hidden)}'
          : 'Tilt the phone down to show your ${_name(hidden)}',
    MotionFramingStatus.moveCloser => 'Come a little closer',
    MotionFramingStatus.ready => "You're in view.",
  };
  final String words = switch (controller.framingStatus) {
    MotionFramingStatus.lookingForPerson =>
      midMovement
          ? 'Come back'
          : seated
          ? 'Sit here'
          : 'Stand here',
    MotionFramingStatus.multiplePeople => 'Stay in the middle',
    MotionFramingStatus.showMoreBody || MotionFramingStatus.showLowerBody =>
      controller.isHiddenPartUnclear ? 'Show ${_name(hidden)}' : 'Farther away',
    MotionFramingStatus.moveCloser => 'Closer',
    MotionFramingStatus.ready => 'In view',
  };
  return MotionMessage(
    tone: MotionMessageTone.lost,
    icon: AppIcons.hide,
    text: text,
    words: words,
    detail: midMovement ? 'Counting is paused.' : null,
  );
}

/// A second hint for someone who has not managed to get into view for a
/// while, or null. With two people in view it comes at once, because the
/// second one may be there for safety and should not leave.
String? framingHelp(MotionRoutineController controller) =>
    controller.framingStatus == MotionFramingStatus.multiplePeople
    ? 'A helper can stand at your side.'
    : !controller.isFramingStuck
    ? null
    : switch (controller.framingStatus) {
        MotionFramingStatus.showLowerBody || MotionFramingStatus.showMoreBody
            when controller.isHiddenPartUnclear =>
          'Face a light, and move anything in the way.',
        MotionFramingStatus.lookingForPerson =>
          'Use a well-lit room, and keep the phone steady.',
        MotionFramingStatus.showLowerBody =>
          'You can also tilt the phone down slightly.',
        MotionFramingStatus.showMoreBody =>
          'You can also move the phone farther away.',
        _ => null,
      };

String _name(MotionBodyPart? part) => switch (part) {
  MotionBodyPart.head => 'face',
  MotionBodyPart.shoulders => 'shoulders',
  MotionBodyPart.elbows => 'elbows',
  MotionBodyPart.hands => 'hands',
  MotionBodyPart.hips || null => 'hips',
  MotionBodyPart.knees => 'knees',
  MotionBodyPart.feet => 'feet',
};
