import 'package:flutter/material.dart';

import 'motion_coach_layout.dart';
import 'motion_session_panel.dart';
import 'motion_session_stage.dart' show MotionCloseButton;

/// One answer in a session question.
class MotionChoice<T> {
  const MotionChoice(this.label, this.value, {this.isPrimary = false});

  final String label;
  final T value;
  final bool isPrimary;
}

/// Asks a question over a session with full-width buttons.
///
/// Returns null when the person closes the sheet, which always means that
/// the session goes on.
Future<T?> showMotionChoice<T>(
  BuildContext context, {
  required String title,
  required String body,
  required List<MotionChoice<T>> choices,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: motionSheet,
  constraints: const BoxConstraints(maxWidth: motionContentMaxWidth),
  builder: (BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 30, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          MotionNotice(title: title, body: body),
          const SizedBox(height: 28),
          MotionButtonStack(
            buttons: <Widget>[
              for (final MotionChoice<T> choice in choices)
                MotionCapsuleButton(
                  label: choice.label,
                  isPrimary: choice.isPrimary,
                  onPressed: () => Navigator.of(context).pop(choice.value),
                ),
            ],
          ),
        ],
      ),
    ),
  ),
);

/// A title and one explanation on a dark ground.
class MotionNotice extends StatelessWidget {
  const MotionNotice({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            title,
            textScaler: scaler.clamp(maxScaleFactor: 1.4),
            style: theme.headlineLarge!.copyWith(color: Colors.white),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          body,
          textScaler: scaler.clamp(maxScaleFactor: 1.7),
          style: theme.bodyLarge!.copyWith(
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
      ],
    );
  }
}

/// A session that is not running: paused, or stopped by a problem.
///
/// The buttons stay in view under the text, whatever its size.
class MotionNoticePage extends StatelessWidget {
  const MotionNoticePage({
    super.key,
    required this.onClose,
    required this.picture,
    required this.title,
    required this.body,
    required this.actions,
  });

  final VoidCallback onClose;

  /// Fills the space above the text. It gives way to large text.
  final Widget picture;
  final String title;
  final String body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SafeArea(
    minimum: const EdgeInsets.only(bottom: 16),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: MotionCloseButton(onPressed: onClose),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints box) =>
                    SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: <Widget>[
                            if (box.maxHeight > 380)
                              SizedBox(
                                height: box.maxHeight * 0.58,
                                width: double.infinity,
                                child: ExcludeSemantics(child: picture),
                              ),
                            const SizedBox(height: 24),
                            MotionNotice(title: title, body: body),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                    ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: MotionButtonStack(buttons: actions),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Full-width buttons, one under the other.
class MotionButtonStack extends StatelessWidget {
  const MotionButtonStack({super.key, required this.buttons});

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.5,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (int index, Widget button) in buttons.indexed) ...<Widget>[
          if (index > 0) const SizedBox(height: 12),
          button,
        ],
      ],
    ),
  );
}

/// How the person wants to leave a session that has started.
enum MotionExit { keepGoing, finish, discard }

/// Asks before a started session is left.
///
/// [canFinish] is true when at least one movement was counted, and
/// [isRecorded] when leaving would delete a recording.
Future<MotionExit?> askHowToLeave(
  BuildContext context, {
  required bool canFinish,
  required bool isRecorded,
}) => showMotionChoice<MotionExit>(
  context,
  title: 'Stop here?',
  body: switch ((canFinish, isRecorded)) {
    (true, true) =>
      'You can see your report on the movements so far. If you leave without '
          'it, the recording is deleted.',
    (true, false) =>
      'You can save the movements you did, or leave without saving.',
    (false, true) =>
      'No movement has been counted yet. If you leave, the recording is '
          'deleted.',
    (false, false) =>
      'No movement has been counted yet, so there is nothing to save.',
  },
  choices: <MotionChoice<MotionExit>>[
    if (canFinish)
      MotionChoice<MotionExit>(
        isRecorded ? 'See my report' : 'Save and finish',
        MotionExit.finish,
        isPrimary: true,
      ),
    MotionChoice<MotionExit>(
      'Keep going',
      MotionExit.keepGoing,
      isPrimary: !canFinish,
    ),
    MotionChoice<MotionExit>(
      isRecorded ? 'Delete and leave' : 'Leave without saving',
      MotionExit.discard,
    ),
  ],
);
