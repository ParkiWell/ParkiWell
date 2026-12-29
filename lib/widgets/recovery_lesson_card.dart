import 'package:flutter/material.dart';

import '../Recovery/recovery_data.dart';
import '../Recovery/session_thumbnail.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'app_page.dart' show scaledIconSize;

/// One guided session of a library: its picture, its title, and what helps a
/// person choose it. The whole row opens the session.
class RecoveryLessonCard extends StatelessWidget {
  final GuidedSession session;

  /// Times this session has been done.
  final int sessionCount;

  /// A capability of the session, such as the motion check.
  final String? badgeLabel;
  final VoidCallback onStart;

  const RecoveryLessonCard({
    super.key,
    required this.session,
    required this.sessionCount,
    required this.onStart,
    this.badgeLabel,
  });

  /// Text scale above which the picture sits above the text.
  static const double _stackedTextScale = 1.3;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final stacked =
        MediaQuery.textScalerOf(context).scale(1) > _stackedTextScale;
    final times = sessionCount == 1 ? 'once' : '$sessionCount times';

    final picture = SessionThumbnail(
      videoId: session.videoId,
      kind: session.kind,
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(session.title, style: textTheme.titleMedium),
        if (session.lengthLabel case final length?) ...[
          const SizedBox(height: 3),
          Text(length, style: textTheme.bodyMedium),
        ],
        if (sessionCount > 0)
          _Fact(
            icon: AppIcons.checkCircle,
            color: colors.success,
            text: 'Done $times',
          ),
        if (badgeLabel case final badge?)
          _Fact(
            icon: AppIcons.motionCoach,
            color: colors.movement,
            text: badge,
          ),
      ],
    );

    return Semantics(
      button: true,
      label: [
        'Open ${session.title}',
        session.spokenSummary,
        if (sessionCount > 0) 'Done $times',
        ?badgeLabel,
      ].join('. '),
      excludeSemantics: true,
      onTap: onStart,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () {
            HapticUtils.lightImpact();
            onStart();
          },
          borderRadius: BorderRadius.circular(AppRadius.control),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [picture, const SizedBox(height: 12), details],
                  )
                : Row(
                    children: [
                      SizedBox(width: 136, child: picture),
                      const SizedBox(width: 16),
                      Expanded(child: details),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// A short fact with a glyph. The glyph stays on the first line when the
/// text wraps.
class _Fact extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _Fact({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Icon(icon, color: color, size: scaledIconSize(context, 17)),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: context.colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
