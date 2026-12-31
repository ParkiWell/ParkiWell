import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show wordingFor;

import '../theme/app_theme.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/modern_button.dart';
import '../widgets/step_list.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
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
}) => showAppSheet<T>(
  context: context,
  backgroundColor: motionSheet,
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
                      // The pinned answer is right below this list, and a finger
                      // that shakes must not reach this one by mistake.
                      if (pinsFirst) const SizedBox(height: AppSpace.target),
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

/// A title with an explanation, short points, or both on a dark ground.
class MotionNotice extends StatelessWidget {
  const MotionNotice({
    super.key,
    required this.title,
    this.body,
    this.points = const <Fact>[],
  });

  final String title;
  final String? body;
  final List<Fact> points;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final Color words = Colors.white.withValues(alpha: 0.9);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          liveRegion: true,
          child: WholeWordText(
            title,
            style: theme.headlineMedium!.copyWith(color: Colors.white),
          ),
        ),
        if (body case final String body) ...<Widget>[
          const SizedBox(height: 12),
          Text(body, style: theme.bodyLarge!.copyWith(color: words)),
        ],
        if (points.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          IconLines(points, color: motionFollow, textColor: words),
        ],
      ],
    );
  }
}

/// A page of a session without the camera picture.
///
/// The buttons stay in view under the text, or beside it in a low, wide window.
/// At a large text size only the first one does, and the others follow the
/// text.
class MotionStillPage extends StatelessWidget {
  const MotionStillPage({
    super.key,
    required this.onClose,
    required this.children,
    required this.actions,
    this.notes = const <Widget>[],
    this.end,
    this.isLow = false,
  });

  final VoidCallback onClose;
  final List<Widget> children;
  final List<Widget> actions;

  /// Beside the close button, and in the other corner.
  final List<Widget> notes;
  final Widget? end;

  /// Puts the text next to the buttons at the bottom of a tall page.
  final bool isLow;

  @override
  Widget build(BuildContext context) {
    final Size page = MediaQuery.sizeOf(context);
    final bool isWide = page.width > page.height && page.height < 620;
    final int pinned = usesLargeText(context) && !isWide ? 1 : actions.length;
    final List<Widget> scrolled = actions.skip(pinned).toList();
    final Widget text = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) =>
          SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Column(
                mainAxisAlignment: isLow && !usesLargeText(context)
                    ? MainAxisAlignment.end
                    : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const SizedBox(height: 16),
                  ...children,
                  const SizedBox(height: 16),
                  if (scrolled.isNotEmpty) ...<Widget>[
                    MotionButtonStack(buttons: scrolled),
                    const SizedBox(height: 24),
                  ],
                ],
              ),
            ),
          ),
    );
    final Widget buttons = MotionButtonStack(
      buttons: actions.take(pinned).toList(),
    );
    return SafeArea(
      minimum: const EdgeInsets.only(bottom: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isWide ? double.infinity : motionContentMaxWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Row(
                  children: <Widget>[
                    MotionCloseButton(onPressed: onClose),
                    for (final Widget note in notes) ...<Widget>[
                      const SizedBox(width: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 134),
                        child: note,
                      ),
                    ],
                    const SizedBox(width: 10),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: FittedBox(fit: BoxFit.scaleDown, child: end),
                      ),
                    ),
                  ],
                ),
              ),
              if (isWide)
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Expanded(flex: 3, child: text),
                      Expanded(
                        flex: 2,
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: buttons,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else ...<Widget>[
                Expanded(child: text),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: buttons,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A picture above a [MotionNotice], such as a problem with the camera.
class MotionNoticePage extends StatelessWidget {
  const MotionNoticePage({
    super.key,
    required this.onClose,
    required this.picture,
    required this.title,
    required this.actions,
    this.body,
    this.points = const <Fact>[],
  });

  final VoidCallback onClose;

  /// Stands above the text and gives way to large text.
  final Widget picture;
  final String title;
  final String? body;
  final List<Fact> points;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final double height = MediaQuery.sizeOf(context).height;
    return MotionStillPage(
      onClose: onClose,
      actions: actions,
      isLow: true,
      children: <Widget>[
        if (height > 620 && !usesLargeText(context)) ...<Widget>[
          SizedBox(
            height: height * 0.32,
            child: ExcludeSemantics(child: picture),
          ),
          const SizedBox(height: 24),
        ],
        MotionNotice(title: title, body: body, points: points),
      ],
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
/// [repetitions] is how many were counted, and [isRecorded] is true for a single
/// exercise, which has a recording and a report. [wasPaused] is true when the
/// question came up over a pause.
Future<MotionExit?> askHowToLeave(
  BuildContext context, {
  required int repetitions,
  required bool isRecorded,
  required bool wasPaused,
}) => showMotionChoice<MotionExit>(
  context,
  title: 'End this session?',
  body: switch ((repetitions > 0, isRecorded)) {
    (true, true) =>
      "You've completed ${counted(repetitions, 'repetition')}. Discarding the "
          'session deletes its results and recording.',
    (true, false) =>
      "You've completed ${counted(repetitions, 'repetition')}. Discarding the "
          'session deletes its results.',
    (false, true) =>
      "Motion Coach hasn't counted any repetitions yet. If you end the "
          'session, the recording will be deleted.',
    (false, false) =>
      "Motion Coach hasn't counted any repetitions yet, so there's nothing to "
          'save.',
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
    if (repetitions > 0)
      MotionChoice<MotionExit>(
        isRecorded ? 'End and view results' : 'End and save results',
        MotionExit.finish,
      ),
    MotionChoice<MotionExit>(
      repetitions > 0 ? 'Discard session' : 'End session',
      MotionExit.discard,
      isDestructive: true,
    ),
  ],
);

/// Asks before an exercise of a routine is left out. Returns true to skip it.
///
/// [next] is the exercise after it, or null when it is the last one.
/// [repetitions] is how many of it are done, or null before it has started.
Future<bool> askToSkip(
  BuildContext context, {
  required MotionExerciseDefinition exercise,
  required MotionExerciseDefinition? next,
  required int? repetitions,
}) async =>
    await showMotionChoice<bool>(
      context,
      title: 'Skip ${wordingFor(exercise.exerciseId).plural}?',
      body: <String>[
        next == null
            ? 'This is the last exercise, so skipping it ends the routine.'
            : "You'll move on to ${wordingFor(next.exerciseId).plural}.",
        if (repetitions != null && repetitions > 0)
          "The repetitions you've already done will still count.",
      ].join(' '),
      choices: <MotionChoice<bool>>[
        MotionChoice<bool>(
          repetitions == null ? 'Go back' : 'Continue exercise',
          false,
          isPrimary: true,
        ),
        const MotionChoice<bool>('Skip exercise', true),
      ],
    ) ??
    false;
