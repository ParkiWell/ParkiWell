import '../theme/app_icons.dart';
import 'motion_coach_session.dart';
import 'motion_exercise_catalog.dart';
import 'motion_routine_controller.dart';
import 'motion_session_cue.dart';

/// What to do next so that the coach can see enough, one step at a time.
///
/// The words are read from two metres away and spoken as well.
MotionMessage framingMessage(
  MotionRoutineController controller,
  MotionExerciseDefinition exercise, {
  bool midMovement = false,
}) {
  final bool seated = exercise.posture == MotionExercisePosture.seated;
  final MotionBodyPart? hidden = controller.hiddenPart;
  final String text = switch (controller.framingStatus) {
    MotionFramingStatus.lookingForPerson =>
      midMovement
          ? 'Move back into the picture'
          : seated
          ? 'Sit where you see yourself'
          : 'Stand where you see yourself',
    MotionFramingStatus.multiplePeople => 'Only you in the picture, please',
    MotionFramingStatus.showMoreBody || MotionFramingStatus.showLowerBody =>
      'Move back to show your ${_name(hidden)}',
    MotionFramingStatus.moveCloser => 'Come a little closer',
    MotionFramingStatus.ready => 'Good. Stay right there',
  };
  return MotionMessage(
    tone: MotionMessageTone.lost,
    icon: AppIcons.hide,
    text: text,
    detail: midMovement ? 'Counting waits until I can see you.' : null,
  );
}

/// A second hint for someone who has not managed to get into view for a
/// while, or null.
String? framingHelp(MotionRoutineController controller) =>
    !controller.isFramingStuck
    ? null
    : switch (controller.framingStatus) {
        MotionFramingStatus.lookingForPerson =>
          'More light in front of you helps, and so does a phone that stands '
              'still.',
        MotionFramingStatus.showLowerBody =>
          'You can also tilt the phone down a little.',
        MotionFramingStatus.showMoreBody =>
          'You can also move the phone further away.',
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
