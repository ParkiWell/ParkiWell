import 'package:flutter/material.dart';

import '../Recovery/recovery_data.dart';
import '../Recovery/session_thumbnail.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show scaledIconSize;
import 'canvas_rows.dart' show RowChevron;

/// One guided video of a list: its picture, its title, and what helps a person
/// choose it. The whole row opens the video.
class RecoveryLessonCard extends StatelessWidget {
  final GuidedSession session;

  /// Times this session has been completed.
  final int sessionCount;

  /// Whether Motion Coach has an exercise of this session.
  final bool worksWithCoach;
  final VoidCallback onStart;

  const RecoveryLessonCard({
    super.key,
    required this.session,
    required this.onStart,
    this.sessionCount = 0,
    this.worksWithCoach = false,
  });

  static const String _coachLabel = 'Works with Motion Coach';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    // Every video is on YouTube, so a list of them names only who made it.
    final source = session.source.replaceFirst(' (YouTube)', '');

    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: WholeWordText(session.title, style: textTheme.titleSmall),
            ),
            // The picture of a video says the same at ordinary sizes.
            if (large) ...[
              const SizedBox(width: AppSpace.s2),
              const RowChevron(),
            ],
          ],
        ),
        const SizedBox(height: AppSpace.hair),
        // Without the picture, the glyph says that the row is a video.
        if (large)
          _Fact(
            icon: AppIcons.play,
            color: colors.textSecondary,
            text: session.lengthLabel ?? 'Video',
          ),
        if (source.isNotEmpty)
          WholeWordText(source, style: textTheme.bodyMedium),
        if (sessionCount > 0)
          _Fact(
            icon: AppIcons.checkCircle,
            color: colors.success,
            text: completionLabel(sessionCount),
          ),
        if (worksWithCoach)
          _Fact(
            icon: AppIcons.motionCoach,
            color: colors.movement,
            text: _coachLabel,
          ),
      ],
    );

    return Semantics(
      button: true,
      label: [
        'Open ${session.title}',
        session.spokenSummary,
        if (source.isNotEmpty) 'From $source',
        if (sessionCount > 0) completionLabel(sessionCount),
        if (worksWithCoach) _coachLabel,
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSpace.row),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.s3),
              // Large text needs the width of the picture.
              child: large
                  ? DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: colors.divider),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: AppSpace.s4),
                        child: words,
                      ),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SessionThumbnail(
                          videoId: session.videoId,
                          kind: session.kind,
                          width: 128,
                          length: session.lengthLabel,
                        ),
                        const SizedBox(width: AppSpace.s4),
                        Expanded(child: words),
                      ],
                    ),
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
    final style = Theme.of(context).textTheme.bodyMedium!;
    final line =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: line,
            child: Icon(icon, color: color, size: scaledIconSize(context, 17)),
          ),
          const SizedBox(width: 6),
          Expanded(child: WholeWordText(text, style: style)),
        ],
      ),
    );
  }
}
