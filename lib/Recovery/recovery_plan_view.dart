import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../services/feature_flags.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';
import '../widgets/motion_coach_entry.dart' show openMotionCoach;
import '../widgets/recovery_lesson_card.dart';
import '../widgets/reveal.dart';
import '../widgets/silk.dart';
import 'exercise.dart';
import 'recovery_data.dart';
import 'session_thumbnail.dart';
import 'speech.dart';
import 'week_panel.dart';

/// The Plan view: a suggested session, the week so far, more suggestions, and
/// the libraries.
class RecoveryPlanView extends StatelessWidget {
  final RecoverySnapshot data;
  final ValueChanged<GuidedSession> onStart;
  final VoidCallback onEditGoal;
  final VoidCallback onLog;
  final GlobalKey? editGoalKey;

  /// True on the first visit, when the page brings its content in once.
  final bool animateIn;

  const RecoveryPlanView({
    super.key,
    required this.data,
    required this.onStart,
    required this.onEditGoal,
    required this.onLog,
    required this.animateIn,
    this.editGoalKey,
  });

  Widget _entrance(Widget child, {Duration delay = Duration.zero}) =>
      animateIn ? Reveal(delay: delay, child: child) : child;

  @override
  Widget build(BuildContext context) {
    final next = data.plan.firstOrNull;
    final later = data.plan.skip(1).toList(growable: false);

    return CustomScrollView(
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
                if (next != null) ...[
                  _entrance(_SuggestedSession(session: next, onStart: onStart)),
                  const SizedBox(height: AppSpace.section),
                ],
                _entrance(
                  WeekPanel(
                    week: data.week,
                    onEditGoal: onEditGoal,
                    onLog: onLog,
                    editGoalKey: editGoalKey,
                  ),
                  delay: const Duration(milliseconds: 90),
                ),
                if (later.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.section),
                  const SectionHeading(
                    title: 'More suggestions',
                    description:
                        'Based on your weekly goals and completed sessions.',
                  ),
                  const SizedBox(height: AppSpace.s2),
                  for (final session in later)
                    RecoveryLessonCard(
                      session: session,
                      showKind: true,
                      onStart: () => onStart(session),
                    ),
                ],
                const SizedBox(height: AppSpace.section),
                const CanvasHeading(title: 'Browse all sessions'),
                const SizedBox(height: AppSpace.s1),
                const _BrowseRows(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SuggestedSession extends StatelessWidget {
  final GuidedSession session;
  final ValueChanged<GuidedSession> onStart;

  const _SuggestedSession({required this.session, required this.onStart});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodyLarge?.copyWith(
      color: Colors.white.withValues(alpha: 0.92),
    );
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Suggested session',
          style: textTheme.titleSmall?.copyWith(color: Colors.white),
        ),
        const SizedBox(height: AppSpace.s1),
        MetadataLine([session.kind.label, ?session.lengthLabel], style: muted),
      ],
    );

    return HeroSurface(
      seed: session.kind == PracticeKind.speech ? 2.4 : 1.3,
      padding: const EdgeInsets.all(AppSpace.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            label:
                'Suggested session. ${session.title}. '
                '${session.spokenSummary}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Large text needs the width of the picture, so that the title
                // and the button share the first screen.
                if (usesLargeText(context))
                  facts
                else
                  Row(
                    children: [
                      _FramedPicture(session: session),
                      const SizedBox(width: AppSpace.s4),
                      Expanded(child: facts),
                    ],
                  ),
                const SizedBox(height: AppSpace.s4),
                Text(
                  session.title,
                  style: textTheme.headlineMedium?.copyWith(
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.card),
          ModernButton(
            text: 'Start session',
            icon: AppIcons.play,
            backgroundColor: Colors.white,
            textColor: SilkPalette.card.deep,
            onPressed: () => onStart(session),
          ),
        ],
      ),
    );
  }
}

/// The still of the session as a small print laid on the silk.
class _FramedPicture extends StatelessWidget {
  final GuidedSession session;

  const _FramedPicture({required this.session});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 132,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(AppRadius.control),
        boxShadow: [
          BoxShadow(
            color: SilkPalette.card.deep.withValues(alpha: 0.5),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: SessionThumbnail(
        videoId: session.videoId,
        kind: session.kind,
        borderRadius: AppRadius.control - 3,
        background: SilkPalette.card.light,
        glyphColor: Colors.white,
      ),
    );
  }
}

class _BrowseRows extends StatelessWidget {
  const _BrowseRows();

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Widget _glyph(BuildContext context, PracticeKind kind) => SizedBox(
    width: 48,
    child: Icon(kind.icon, size: 28, color: kind.colorOf(context.colors)),
  );

  @override
  Widget build(BuildContext context) {
    // The Motion Coach row follows its feature flag, which can change while
    // the tab is open.
    return ListenableBuilder(
      listenable: FeatureFlags.shared,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (motionCoachAvailable)
            CanvasRow(
              leading: _glyph(context, PracticeKind.motionCoach),
              title: 'Motion Coach',
              subtitle: 'Guided exercises with real-time movement feedback',
              onTap: () => openMotionCoach(context),
            ),
          CanvasRow(
            leading: _glyph(context, PracticeKind.movement),
            title: 'Movement sessions',
            subtitle: 'Mobility, balance, and strength',
            onTap: () => _open(context, const ExerciseScreen()),
          ),
          CanvasRow(
            leading: _glyph(context, PracticeKind.speech),
            title: 'Speech sessions',
            subtitle: 'Voice, clarity, breathing, and pace',
            onTap: () => _open(context, const SpeechScreen()),
          ),
        ],
      ),
    );
  }
}
