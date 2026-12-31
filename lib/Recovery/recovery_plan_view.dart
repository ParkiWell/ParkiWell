import 'package:flutter/material.dart';

import '../motion_coach/figure/motion_figure.dart';
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_exercise_catalog.dart';
import '../motion_coach/motion_exercise_page.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/edge_text_button.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/motion_coach_entry.dart' show openMotionCoach;
import '../widgets/practice_card.dart';
import '../widgets/reveal.dart';
import 'exercise.dart';
import 'recovery_data.dart';
import 'speech.dart';
import 'suggested_video_card.dart';
import 'week_panel.dart';

/// The Plan view: one practice to start with, the week so far, and every way to
/// practice.
///
/// The card at the top has the one filled button of the page. It holds a Motion
/// Coach exercise, or a video for someone who put speech first.
class RecoveryPlanView extends StatelessWidget {
  final RecoverySnapshot data;
  final ValueChanged<GuidedSession> onOpen;
  final VoidCallback onEditGoal;

  /// Records a session that was done away from the app.
  final VoidCallback onLog;

  /// True on the first visit, when the page brings its content in once.
  final bool animateIn;

  const RecoveryPlanView({
    super.key,
    required this.data,
    required this.onOpen,
    required this.onEditGoal,
    required this.onLog,
    required this.animateIn,
  });

  Widget _entrance(Widget child, {Duration delay = Duration.zero}) =>
      animateIn ? Reveal(delay: delay, child: child) : child;

  @override
  Widget build(BuildContext context) => PageScroll.slivers(
    key: const PageStorageKey('recovery-plan-scroll'),
    physics: const BouncingScrollPhysics(),
    slivers: [
      const FloatingTabsInset(),
      SliverPadding(
        padding: pagePadding(context).copyWith(top: 0),
        // The plan has a fixed, short length. One box keeps its entrance
        // from replaying when a part scrolls out and back.
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (data.leadExercise case final exercise?)
                _entrance(
                  _SuggestedExercise(
                    exercise: exercise,
                    isFirst: data.coach.next == null,
                    doneToday: data.coach.doneToday,
                  ),
                )
              else if (data.leadVideo case final video?)
                _entrance(
                  SuggestedVideoCard(
                    session: video,
                    onOpen: () => onOpen(video),
                  ),
                ),
              const SizedBox(height: AppSpace.s6),
              _entrance(
                WeekPanel(
                  week: data.week,
                  kinds: data.kinds,
                  onEditGoal: onEditGoal,
                ),
                delay: const Duration(milliseconds: 90),
              ),
              const SizedBox(height: AppSpace.s6),
              const SectionHeading(title: 'Ways to practice'),
              const SizedBox(height: AppSpace.s1),
              _Ways(kinds: data.kinds),
              const SizedBox(height: AppSpace.s2),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: EdgeTextButton(
                  text: 'Log a session',
                  icon: AppIcons.add,
                  onPressed: onLog,
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// The Motion Coach exercise to do next. The list of ways below it opens all
/// exercises, so the card has one button.
class _SuggestedExercise extends StatelessWidget {
  final MotionExerciseDefinition exercise;

  /// Before the first exercise, the card also says what Motion Coach is.
  final bool isFirst;
  final String? doneToday;

  const _SuggestedExercise({
    required this.exercise,
    required this.isFirst,
    required this.doneToday,
  });

  @override
  Widget build(BuildContext context) => PracticeCard(
    picture: MotionFigure.still(exercise: exercise, onStage: false),
    title: 'Motion Coach',
    intro: isFirst ? 'Guided exercises, with or without the camera.' : null,
    next: exercise.shortTitle,
    facts: [
      exercise.postureLabel,
      '${exercise.recordingRepetitionLabel} repetitions',
    ],
    doneToday: doneToday,
    isFilled: true,
    main: PracticeAction(
      'View exercise',
      () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MotionExercisePage(exercise: exercise),
        ),
      ),
      semanticLabel: 'View exercise, ${exercise.shortTitle}',
    ),
  );
}

/// Every way to practice, each with one name and one row.
class _Ways extends StatelessWidget {
  final List<PracticeKind> kinds;

  const _Ways({required this.kinds});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final kind in kinds)
        if (kind == PracticeKind.speech)
          _row(
            context,
            icon: PracticeKind.speech.icon,
            color: context.colors.speech,
            title: 'Speech videos',
            subtitle: 'Voice and speech practice',
            onTap: () => _open(context, const SpeechScreen()),
          )
        else ...[
          // The card above already leads to Motion Coach, so the way that needs
          // no camera comes first here.
          _row(
            context,
            icon: PracticeKind.movement.icon,
            title: 'Movement videos',
            subtitle: 'Follow along without a camera',
            onTap: () => _open(context, const ExerciseScreen()),
          ),
          if (motionCoachAvailable) ...[
            _row(
              context,
              icon: AppIcons.motionCoach,
              title: 'Motion Coach exercises',
              subtitle: 'With or without camera feedback',
              onTap: () => openMotionCoach(context),
            ),
            _row(
              context,
              icon: AppIcons.routine,
              title: 'Motion Coach routines',
              subtitle: 'Several exercises with the camera',
              onTap: () => openMotionCoach(context, showsRoutines: true),
            ),
          ],
        ],
    ],
  );

  static void _open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  static Widget _row(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Color? color,
  }) => CanvasRow(
    leading: SizedBox(
      width: 40,
      child: Icon(icon, size: 28, color: color ?? context.colors.movement),
    ),
    title: title,
    subtitle: subtitle,
    onTap: onTap,
  );
}
