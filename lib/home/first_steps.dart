import 'dart:async';

import 'package:flutter/material.dart';

import '../Manage/symptom_shortcuts.dart' show openSymptomForm;
import '../motion_coach/figure/motion_figure.dart';
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_exercise_catalog.dart'
    show seatedArmRaiseExercise;
import '../profile/care_focus_view.dart';
import '../services/care_focus.dart';
import '../services/tutorial_service.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/motion_coach_entry.dart' show openMotionCoach;
import '../widgets/practice_card.dart';
import '../widgets/reveal.dart';

/// Home before the first record: one thing to start with, which follows the
/// focus, and the ways to the others. Without a focus they are equal rows.
class FirstSteps extends StatelessWidget {
  const FirstSteps({super.key, required this.focus});

  final CareFocus? focus;

  @override
  Widget build(BuildContext context) {
    final focus = this.focus;
    final rows = [
      for (final step in _Step.values)
        if (step.focus != focus && step != _Step.speech) step,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (focus != null) ...[
          Reveal(child: _lead(context, _Step.of(focus))),
          const SizedBox(height: AppSpace.section),
        ],
        GroupedSection(
          header: focus == null ? 'Choose where to start' : 'You can also',
          children: [
            for (final step in rows)
              Semantics(
                button: true,
                child: GroupedRow(
                  icon: step.icon,
                  iconColor: step.color(context.colors),
                  title: step.action,
                  subtitle: step.detail,
                  onTap: () => step.open(context),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.s6),
        CanvasRow(
          leading: Icon(
            AppIcons.tour,
            size: scaledIconSize(context, 24),
            color: context.colors.textSecondary,
          ),
          title: 'Take a quick tour',
          onTap: TutorialService().request,
        ),
        if (focus == null) ...[
          Divider(height: 1, color: context.colors.divider),
          CanvasRow(
            leading: Icon(
              AppIcons.adjust,
              size: scaledIconSize(context, 24),
              color: context.colors.textSecondary,
            ),
            title: chooseHomeOrder,
            onTap: () => unawaited(openHealthPriorities(context)),
          ),
        ],
      ],
    );
  }

  Widget _lead(BuildContext context, _Step step) => PracticeCard(
    picture: step == _Step.movement && motionCoachAvailable
        ? const MotionFigure.still(
            exercise: seatedArmRaiseExercise,
            onStage: false,
          )
        : Icon(step.icon, size: 36, color: step.color(context.colors)),
    title: step.title,
    intro: step.intro,
    isFilled: true,
    main: PracticeAction(step.action, () => step.open(context)),
  );
}

/// A first thing to do, one for each area.
enum _Step {
  medications(CareFocus.medications, AppIcons.medication),
  symptoms(CareFocus.symptoms, AppIcons.symptom),
  movement(CareFocus.movement, AppIcons.movement),
  speech(CareFocus.speech, AppIcons.speech);

  const _Step(this.focus, this.icon);

  factory _Step.of(CareFocus focus) =>
      values.firstWhere((step) => step.focus == focus);

  final CareFocus focus;
  final IconData icon;

  Color color(AppColors colors) => switch (this) {
    medications => colors.medication,
    symptoms => colors.symptom,
    movement => colors.movement,
    speech => colors.speech,
  };

  /// The button of the card, and the title of the row.
  String get action => switch (this) {
    medications => 'Add a medication',
    symptoms => 'Log a symptom',
    movement =>
      motionCoachAvailable ? 'Try an exercise' : 'Browse movement videos',
    speech => 'Browse speech videos',
  };

  String get title => switch (this) {
    medications => 'Keep track of your doses',
    symptoms => 'Keep track of your symptoms',
    movement =>
      motionCoachAvailable
          ? 'Exercise with Motion Coach'
          : 'Exercise with a video',
    speech => 'Practice your speech',
  };

  /// What the card says about [action].
  String get intro => switch (this) {
    medications => 'Add your medications and the times you take them.',
    symptoms =>
      'Record your symptoms and how severe they are, then look back at how '
          'they change.',
    movement =>
      motionCoachAvailable
          ? 'Motion Coach uses your camera to count repetitions and give you '
                'feedback.'
          : 'Choose from guided videos for strength, balance, and mobility.',
    speech => 'Follow guided videos with voice and speech exercises.',
  };

  /// What the row says about [action].
  String get detail => switch (this) {
    medications => 'Track your daily doses',
    symptoms => 'See how your symptoms change over time',
    movement =>
      motionCoachAvailable
          ? 'Get feedback from Motion Coach'
          : 'Strength, balance, and mobility',
    speech => 'Practice your voice and speech',
  };

  void open(BuildContext context) {
    switch (this) {
      case symptoms:
        openSymptomForm(context);
      case movement when motionCoachAvailable:
        HapticUtils.lightImpact();
        openMotionCoach(context);
      case medications || movement || speech:
        HapticUtils.lightImpact();
        Navigator.pushNamed(context, switch (this) {
          medications => '/editScheduleScreen',
          speech => '/speechScreen',
          _ => '/exerciseScreen',
        });
    }
  }
}
