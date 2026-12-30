import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/motion_coach_entry.dart';
import '../widgets/recovery_lesson_card.dart';
import '../widgets/reveal.dart';
import 'exercise.dart';
import 'recovery_data.dart';
import 'speech.dart';
import 'suggested_video_card.dart';
import 'week_panel.dart';

/// The Plan view: one practice to start with, every way to practice, the week
/// so far, and a video of each kind.
///
/// Motion Coach leads, or a speech session for someone who put speech first. The
/// other one of the two follows, so both keep a place of their own.
class RecoveryPlanView extends StatelessWidget {
  final RecoverySnapshot data;
  final ValueChanged<GuidedSession> onOpen;
  final VoidCallback onEditGoal;
  final VoidCallback onLog;
  final GlobalKey? editGoalKey;

  /// True on the first visit, when the page brings its content in once.
  final bool animateIn;

  const RecoveryPlanView({
    super.key,
    required this.data,
    required this.onOpen,
    required this.onEditGoal,
    required this.onLog,
    required this.animateIn,
    this.editGoalKey,
  });

  Widget _entrance(Widget child, {Duration delay = Duration.zero}) =>
      animateIn ? Reveal(delay: delay, child: child) : child;

  @override
  Widget build(BuildContext context) {
    final lead = data.leadVideo;
    return PageScroll.slivers(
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
                if (lead != null) ...[
                  _entrance(
                    SuggestedVideoCard(
                      session: lead,
                      reason: data.reason,
                      onOpen: () => onOpen(lead),
                    ),
                  ),
                  const SizedBox(height: AppSpace.tight),
                ],
                if (motionCoachAvailable) ...[
                  _entrance(
                    MotionCoachEntry(
                      practice: data.coach,
                      isFilled: lead == null,
                      reason: lead == null ? data.reason : null,
                    ),
                  ),
                  const SizedBox(height: AppSpace.tight),
                ],
                const SizedBox(height: AppSpace.tight),
                const SectionHeading(title: 'Ways to practice'),
                const SizedBox(height: AppSpace.s1),
                _Ways(kinds: data.kinds),
                const SizedBox(height: AppSpace.section),
                _entrance(
                  WeekPanel(
                    week: data.week,
                    kinds: data.kinds,
                    onEditGoal: onEditGoal,
                    onLog: onLog,
                    editGoalKey: editGoalKey,
                  ),
                  delay: const Duration(milliseconds: 90),
                ),
                if (data.videos.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.section),
                  const SectionHeading(title: 'Suggested videos'),
                  const SizedBox(height: AppSpace.s2),
                  for (final session in data.videos)
                    RecoveryLessonCard(
                      session: session,
                      showKind: true,
                      onStart: () => onOpen(session),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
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
            subtitle: 'Voice and clear speech',
            onTap: () => _open(context, const SpeechScreen()),
          )
        else ...[
          if (motionCoachAvailable) ...[
            _row(
              context,
              icon: AppIcons.motionCoach,
              title: 'Motion Coach exercises',
              subtitle: 'With feedback from your camera',
              onTap: () => openMotionCoach(context),
            ),
            _row(
              context,
              icon: AppIcons.routine,
              title: 'Motion Coach routines',
              subtitle: 'Several exercises with rests',
              onTap: () => openMotionCoach(context, showsRoutines: true),
            ),
          ],
          _row(
            context,
            icon: PracticeKind.movement.icon,
            title: 'Movement videos',
            subtitle: 'Strength, balance, and mobility',
            onTap: () => _open(context, const ExerciseScreen()),
          ),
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
