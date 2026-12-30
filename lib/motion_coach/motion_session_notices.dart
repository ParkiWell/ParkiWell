import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/modern_button.dart';
import 'motion_coach_layout.dart';
import 'motion_session_panel.dart';
import 'motion_session_stage.dart' show MotionCloseButton;

/// One answer in a session question.
class MotionChoice<T> {
  const MotionChoice(
    this.label,
    this.value, {
    this.isPrimary = false,
    this.isDestructive = false,
  });

  final String label;
  final T value;
  final bool isPrimary;

  /// Loses something. It comes last, in red and apart from the others.
  final bool isDestructive;
}

/// Asks a question over a session with full-width buttons.
///
/// The first of [choices] is the safe one, because a shaky tap can open this.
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
  builder: (BuildContext context) =>
      _ChoiceSheet<T>(title: title, body: body, choices: choices),
);

class _ChoiceSheet<T> extends StatelessWidget {
  const _ChoiceSheet({
    required this.title,
    required this.body,
    required this.choices,
  });

  final String title;
  final String body;
  final List<MotionChoice<T>> choices;

  @override
  Widget build(BuildContext context) {
    Widget button(MotionChoice<T> choice) => MotionCapsuleButton(
      label: choice.label,
      isPrimary: choice.isPrimary,
      onPressed: () => Navigator.of(context).pop(choice.value),
    );
    // At a large text size the question and its answers are taller than the
    // screen. The first answer then stays in view below them.
    final bool pinsFirst = usesLargeText(context);
    final List<MotionChoice<T>> listed = <MotionChoice<T>>[
      for (final MotionChoice<T> choice in choices.skip(pinsFirst ? 1 : 0))
        if (!choice.isDestructive) choice,
    ];
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 30, 24, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  MotionNotice(title: title, body: body),
                  if (listed.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 28),
                    MotionButtonStack(
                      buttons: <Widget>[
                        for (final MotionChoice<T> choice in listed)
                          button(choice),
                      ],
                    ),
                  ],
                  for (final MotionChoice<T> choice in choices)
                    if (choice.isDestructive) ...<Widget>[
                      const SizedBox(height: AppSpace.s6),
                      TextActionButton(
                        text: choice.label,
                        color: motionDanger,
                        onPressed: () =>
                            Navigator.of(context).pop(choice.value),
                      ),
                    ],
                ],
              ),
            ),
          ),
          if (pinsFirst)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: MotionButtonStack(
                buttons: <Widget>[button(choices.first)],
              ),
            ),
        ],
      ),
    );
  }
}

/// A title and one explanation on a dark ground.
class MotionNotice extends StatelessWidget {
  const MotionNotice({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            title,
            style: theme.headlineMedium!.copyWith(color: Colors.white),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          body,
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
/// The buttons stay in view under the text. At a large text size only the
/// first one does, and the others follow the text.
class MotionNoticePage extends StatelessWidget {
  const MotionNoticePage({
    super.key,
    this.onClose,
    required this.picture,
    required this.title,
    required this.body,
    required this.actions,
    this.note,
  });

  /// Null leaves the close button out, when [actions] has the way on.
  final VoidCallback? onClose;

  /// Fills the space above the text. It gives way to large text.
  final Widget picture;
  final String title;
  final String body;
  final List<Widget> actions;

  /// A small control beside the close button.
  final Widget? note;

  @override
  Widget build(BuildContext context) {
    final int pinned = usesLargeText(context) ? 1 : actions.length;
    final List<Widget> scrolled = actions.skip(pinned).toList();
    return SafeArea(
      minimum: const EdgeInsets.only(bottom: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (onClose case final VoidCallback close)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Row(
                    children: <Widget>[
                      MotionCloseButton(onPressed: close),
                      const Spacer(),
                      ?note,
                    ],
                  ),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints box) =>
                      SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: box.maxHeight),
                          child: Column(
                            mainAxisAlignment: usesLargeText(context)
                                ? MainAxisAlignment.start
                                : MainAxisAlignment.end,
                            children: <Widget>[
                              if (box.maxHeight > 380 &&
                                  !usesLargeText(context))
                                SizedBox(
                                  height: box.maxHeight * 0.5,
                                  width: double.infinity,
                                  child: ExcludeSemantics(child: picture),
                                ),
                              const SizedBox(height: 24),
                              MotionNotice(title: title, body: body),
                              const SizedBox(height: 24),
                              if (scrolled.isNotEmpty) ...<Widget>[
                                MotionButtonStack(buttons: scrolled),
                                const SizedBox(height: 24),
                              ],
                            ],
                          ),
                        ),
                      ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: MotionButtonStack(
                  buttons: actions.take(pinned).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-width buttons, one under the other.
class MotionButtonStack extends StatelessWidget {
  const MotionButtonStack({super.key, required this.buttons});

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: buttonTextScaler(context)),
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
enum MotionExit { resume, finish, discard }

/// Asks before a started session is left.
///
/// [canFinish] is true when at least one repetition was counted, and
/// [isRecorded] for a single exercise, which has a recording and a report.
/// [wasPaused] is true when the question came up over a pause.
Future<MotionExit?> askHowToLeave(
  BuildContext context, {
  required bool canFinish,
  required bool isRecorded,
  required bool wasPaused,
}) => showMotionChoice<MotionExit>(
  context,
  title: 'End this session?',
  body: switch ((canFinish, isRecorded)) {
    (true, true) =>
      'You can view the results of your completed repetitions. If you discard '
          'the session, its results and recording are deleted.',
    (true, false) =>
      'You can save the results of your completed repetitions, or discard the '
          'session.',
    (false, true) =>
      'No repetitions have been counted yet. If you end the session, the '
          'recording is deleted.',
    (false, false) =>
      'No repetitions have been counted yet, so there is nothing to save.',
  },
  choices: <MotionChoice<MotionExit>>[
    MotionChoice<MotionExit>(
      wasPaused
          ? 'Go back'
          : isRecorded
          ? 'Continue exercise'
          : 'Continue routine',
      MotionExit.resume,
      isPrimary: true,
    ),
    if (canFinish)
      MotionChoice<MotionExit>(
        isRecorded ? 'End and view results' : 'End and save results',
        MotionExit.finish,
      ),
    MotionChoice<MotionExit>(
      canFinish ? 'Discard session' : 'End session',
      MotionExit.discard,
      isDestructive: true,
    ),
  ],
);
