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

/// The Plan view: a suggested session, the ways to browse, the week so far, and
/// more sessions.
///
/// The browse rows come right after the suggestion, so that every kind of
/// practice is in reach without scrolling on most phones.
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
                if (next != null) ...[
                  _entrance(
                    _SuggestedSession(
                      session: next,
                      reason: data.planReason,
                      onStart: onStart,
                    ),
                  ),
                  const SizedBox(height: AppSpace.section),
                ],
                const SectionHeading(title: 'Browse sessions'),
                const SizedBox(height: AppSpace.s1),
                const _BrowseRows(),
                const SizedBox(height: AppSpace.section),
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
                    title: 'More sessions to explore',
                    description:
                        "Based on your weekly goals and the sessions you've "
                        'completed least often.',
                  ),
                  const SizedBox(height: AppSpace.s2),
                  for (final session in later)
                    RecoveryLessonCard(
                      session: session,
                      showKind: true,
                      onStart: () => onStart(session),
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

class _SuggestedSession extends StatelessWidget {
  final GuidedSession session;
  final String reason;
  final ValueChanged<GuidedSession> onStart;

  const _SuggestedSession({
    required this.session,
    required this.reason,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final muted = Colors.white.withValues(alpha: 0.92);
    final largeText = usesLargeText(context);
    final why = Text(
      reason,
      style: textTheme.bodyMedium?.copyWith(color: muted),
    );
    final words = Semantics(
      header: true,
      label:
          'Suggested session. ${session.title}. '
          '${session.spokenSummary}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Suggested session',
            style: textTheme.bodyMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 2),
          Text(
            session.title,
            style: textTheme.headlineSmall?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: AppSpace.s1),
          MetadataLine([
            session.kind.label,
            ?session.lengthLabel,
          ], style: textTheme.bodyMedium?.copyWith(color: Colors.white)),
        ],
      ),
    );

    return HeroSurface(
      seed: session.kind == PracticeKind.speech ? 2.4 : 1.3,
      padding: const EdgeInsets.all(AppSpace.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Large text needs the width of the picture and puts the reason
          // last, so that the title and the button share the first screen.
          if (largeText)
            words
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: words),
                const SizedBox(width: AppSpace.s4),
                _FramedPicture(session: session),
              ],
            ),
          if (!largeText) ...[const SizedBox(height: AppSpace.s3), why],
          const SizedBox(height: AppSpace.s4),
          ModernButton(
            text: 'Start session',
            icon: AppIcons.play,
            backgroundColor: Colors.white,
            textColor: SilkPalette.card.deep,
            onPressed: () => onStart(session),
          ),
          if (largeText) ...[const SizedBox(height: AppSpace.s4), why],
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
      width: 116,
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
              subtitle: 'Exercises with camera feedback',
              onTap: () => openMotionCoach(context),
            ),
          CanvasRow(
            leading: _glyph(context, PracticeKind.movement),
            title: 'Movement sessions',
            subtitle: 'Videos for strength and balance',
            onTap: () => _open(context, const ExerciseScreen()),
          ),
          CanvasRow(
            leading: _glyph(context, PracticeKind.speech),
            title: 'Speech sessions',
            subtitle: 'Videos for voice and clear speech',
            onTap: () => _open(context, const SpeechScreen()),
          ),
        ],
      ),
    );
  }
}
