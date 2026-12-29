import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../services/feature_flags.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/modern_button.dart';
import '../widgets/motion_coach_entry.dart' show openMotionCoach;
import '../widgets/reveal.dart';
import '../widgets/silk.dart';
import 'exercise.dart';
import 'recovery_data.dart';
import 'session_thumbnail.dart';
import 'speech.dart';
import 'week_panel.dart';

/// The Plan view: the next session, the week so far, the sessions after
/// that, and the libraries.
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
                  _entrance(_NextSessionHero(session: next, onStart: onStart)),
                  const SizedBox(height: 28),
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
                  CanvasHeading(
                    title: data.week.isComplete
                        ? 'If you want more'
                        : 'Later this week',
                  ),
                  const SizedBox(height: 8),
                  for (final session in later)
                    _LaterRow(session: session, onStart: onStart),
                ],
                const SizedBox(height: AppSpace.section),
                const CanvasHeading(title: 'Browse all sessions'),
                const SizedBox(height: 8),
                const _BrowseRows(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _NextSessionHero extends StatelessWidget {
  final GuidedSession session;
  final ValueChanged<GuidedSession> onStart;

  const _NextSessionHero({required this.session, required this.onStart});

  /// Text scale above which the picture leaves, so that the title and the
  /// button share the first screen.
  static const double _pictureTextScale = 1.5;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final length = session.lengthLabel;
    final showPicture =
        MediaQuery.textScalerOf(context).scale(1) <= _pictureTextScale;
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (length != null)
          Text(
            length,
            style: textTheme.titleLarge?.copyWith(color: Colors.white),
          ),
        Text(
          session.kind.label,
          style: textTheme.bodyLarge?.copyWith(
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
      ],
    );

    return HeroSurface(
      seed: session.kind == PracticeKind.speech ? 2.4 : 1.3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Semantics(
              header: true,
              label: 'Next session. ${session.title}. ${session.spokenSummary}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showPicture)
                    Row(
                      children: [
                        _FramedPicture(session: session),
                        const SizedBox(width: 18),
                        Expanded(child: facts),
                      ],
                    ),
                  if (showPicture) const SizedBox(height: 20),
                  Text(
                    session.title,
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.6),
                    style: textTheme.headlineLarge?.copyWith(
                      color: Colors.white,
                      fontSize: 32,
                    ),
                  ),
                  if (!showPicture) ...[const SizedBox(height: 12), facts],
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          ModernButton(
            text: 'Start',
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

/// A session after the next one. The whole row starts it.
class _LaterRow extends StatelessWidget {
  final GuidedSession session;
  final ValueChanged<GuidedSession> onStart;

  const _LaterRow({required this.session, required this.onStart});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = session.kind.colorOf(colors);
    return CanvasRow(
      semanticLabel: 'Start ${session.title}. ${session.spokenSummary}',
      title: session.title,
      subtitle: session.summary,
      leading: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.background.blend(accent, 0.14),
          shape: BoxShape.circle,
        ),
        child: SizedBox.square(
          dimension: 48,
          // The triangle looks centered a little to the right of center.
          child: Padding(
            padding: const EdgeInsets.only(left: 3),
            child: Icon(AppIcons.play, size: 18, color: accent),
          ),
        ),
      ),
      onTap: () {
        HapticUtils.lightImpact();
        onStart(session);
      },
    );
  }
}

class _BrowseRows extends StatelessWidget {
  const _BrowseRows();

  void _open(BuildContext context, Widget page) {
    HapticUtils.lightImpact();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Widget _glyph(BuildContext context, PracticeKind kind) => SizedBox(
    width: 48,
    child: Icon(kind.icon, size: 28, color: kind.colorOf(context.colors)),
  );

  @override
  Widget build(BuildContext context) {
    // The motion coach row follows its feature flag, which can change while
    // the tab is open.
    return ListenableBuilder(
      listenable: FeatureFlags.shared,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CanvasRow(
            leading: _glyph(context, PracticeKind.movement),
            title: 'Movement sessions',
            subtitle: 'Mobility, balance, and strength',
            trailing: const RowChevron(),
            onTap: () => _open(context, const ExerciseScreen()),
          ),
          CanvasRow(
            leading: _glyph(context, PracticeKind.speech),
            title: 'Speech sessions',
            subtitle: 'Voice, clarity, breath, and pace',
            trailing: const RowChevron(),
            onTap: () => _open(context, const SpeechScreen()),
          ),
          if (motionCoachAvailable)
            CanvasRow(
              leading: _glyph(context, PracticeKind.motionCoach),
              title: 'Motion coach',
              subtitle: 'Practice with your camera',
              trailing: const RowChevron(),
              onTap: () => openMotionCoach(context),
            ),
        ],
      ),
    );
  }
}
