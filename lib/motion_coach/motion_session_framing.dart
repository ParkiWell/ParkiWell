import 'motion_coach_session.dart';
import 'motion_exercise_catalog.dart';
import 'motion_routine_controller.dart';
import 'motion_session_message.dart';
import 'motion_session_words.dart';

/// What to do next so that the coach can see enough, one step at a time.
///
/// The sentence is spoken as well. [isAway] says that the session has paused
/// because nobody was in view.
MotionMessage framingMessage(
  MotionRoutineController controller,
  MotionExerciseDefinition exercise, {
  bool midMovement = false,
  bool isAway = false,
}) {
  final bool isGone =
      controller.framingStatus == MotionFramingStatus.lookingForPerson;
  final bool sits = exercise.equipment == MotionEquipment.chair;
  final String part = _name(controller.hiddenPart);
  return MotionMessage(
    switch (controller.framingStatus) {
      MotionFramingStatus.lookingForPerson =>
        midMovement || isAway
            ? FramingLines.comeBack
            : sits
            ? FramingLines.sit
            : FramingLines.stand,
      MotionFramingStatus.multiplePeople => FramingLines.middle,
      MotionFramingStatus.showMoreBody || MotionFramingStatus.showLowerBody =>
        controller.isHiddenPartUnclear
            ? FramingLines.unclear(part)
            : exercise.engineSpec.requiredLandmarks.contains('left_hip')
            ? FramingLines.farther(part)
            : FramingLines.tilt(part),
      MotionFramingStatus.moveCloser => FramingLines.closer,
      MotionFramingStatus.ready => SessionLines.inPosition,
    },
    tone: MotionMessageTone.lost,
    spoken: isAway && isGone ? SessionLines.away : null,
  );
}

/// A second hint for someone who has not managed to get into view for a
/// while, or null. With two people in view it comes at once, because the
/// second one may be there for safety and should not leave.
String? framingHelp(MotionRoutineController controller) =>
    controller.framingStatus == MotionFramingStatus.multiplePeople
    ? 'If someone is helping you, they can stand beside you.'
    : !controller.isFramingStuck
    ? null
    : switch (controller.framingStatus) {
        MotionFramingStatus.showLowerBody || MotionFramingStatus.showMoreBody
            when controller.isHiddenPartUnclear =>
          'Face a light source, and move anything that blocks the view.',
        MotionFramingStatus.lookingForPerson =>
          'Use a well-lit room, and keep the phone steady.',
        MotionFramingStatus.showLowerBody =>
          'You can also tilt the phone down slightly.',
        MotionFramingStatus.showMoreBody =>
          'You can also move the phone farther away.',
        _ => null,
      };

String _name(MotionBodyPart? part) =>
    framingParts[(part ?? MotionBodyPart.hips).index];
