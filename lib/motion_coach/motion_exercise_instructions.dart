import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/modern_button.dart';
import 'motion_cue_speaker.dart';
import 'motion_exercise_catalog.dart';

/// Stands before every start of an exercise.
const String motionStopAdvice =
    'Stop if you feel pain, dizziness, or shortness of breath.';

/// How to do [exercise], in short paragraphs: the starting position, the
/// movement and the way back, and what counts.
class MotionExerciseText extends StatelessWidget {
  const MotionExerciseText({super.key, required this.exercise});

  final MotionExerciseDefinition exercise;

  @override
  Widget build(BuildContext context) {
    final TextStyle? style = Theme.of(context).textTheme.bodyLarge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(exercise.start, style: style),
        const SizedBox(height: AppSpace.s2),
        Text('${exercise.movement} ${exercise.finish}', style: style),
        const SizedBox(height: AppSpace.s2),
        Text(exercise.counts, style: style),
        const SizedBox(height: AppSpace.s2),
        Text(
          "Move as far as feels comfortable. You don't need weights.",
          style: style,
        ),
      ],
    );
  }
}

/// Reads the instructions of [exercise] aloud, or stops reading them.
///
/// It stops by itself when it leaves the screen or [isEnabled] becomes false.
class MotionListenButton extends StatefulWidget {
  const MotionListenButton({
    super.key,
    required this.exercise,
    this.isEnabled = true,
    this.speaker,
  });

  final MotionExerciseDefinition exercise;
  final bool isEnabled;

  /// Replaces the voice in tests.
  final MotionCueSpeaker? speaker;

  @override
  State<MotionListenButton> createState() => _MotionListenButtonState();
}

class _MotionListenButtonState extends State<MotionListenButton> {
  /// Opened with the first tap, because most visits do not need a voice.
  MotionCueSpeaker? _speaker;
  bool _isSpeaking = false;

  Future<void> _speak() async {
    final MotionCueSpeaker speaker = _speaker ??=
        widget.speaker ?? PlatformMotionCueSpeaker();
    setState(() => _isSpeaking = true);
    await speaker.speak(widget.exercise.instructions);
    if (mounted) setState(() => _isSpeaking = false);
  }

  void _stop() => unawaited(_speaker?.stop());

  @override
  void didUpdateWidget(MotionListenButton old) {
    super.didUpdateWidget(old);
    if (!widget.isEnabled && old.isEnabled) _stop();
  }

  @override
  void dispose() {
    unawaited(_speaker?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Transform.translate(
      // The words line up with the text above, past the padding of the button.
      offset: const Offset(-AppSpace.s4, 0),
      child: TextActionButton(
        text: _isSpeaking ? 'Stop reading' : 'Listen to the instructions',
        icon: _isSpeaking ? AppIcons.soundOff : AppIcons.sound,
        onPressed: _isSpeaking ? _stop : () => unawaited(_speak()),
      ),
    ),
  );
}
