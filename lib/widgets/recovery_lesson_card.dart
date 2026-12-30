import 'package:flutter/material.dart';

import '../Recovery/recovery_data.dart';
import '../Recovery/session_thumbnail.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show scaledIconSize;

/// One guided session of a list: its picture, its title, and what helps a
/// person choose it. The whole row opens the session.
class RecoveryLessonCard extends StatelessWidget {
  final GuidedSession session;

  /// Times this session has been completed.
  final int sessionCount;

  /// A capability of the session, such as Motion Coach.
  final String? badgeLabel;

  /// True in a list that mixes movement and speech.
  final bool showKind;
  final VoidCallback onStart;

  const RecoveryLessonCard({
    super.key,
    required this.session,
    required this.onStart,
    this.sessionCount = 0,
    this.badgeLabel,
    this.showKind = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    // Every video is on YouTube, so a list of them names only who made it.
    final source = session.source.replaceFirst(' (YouTube)', '');
    final facts = [if (showKind) session.kind.label, ?session.lengthLabel];

    return Semantics(
      button: true,
      label: [
        'Open ${session.title}',
        session.spokenSummary,
        if (source.isNotEmpty) 'From $source',
        if (sessionCount > 0) completionLabel(sessionCount),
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  // Large text needs the width, and the picture only
                  // decorates the title.
                  if (!usesLargeText(context)) ...[
                    SizedBox(
                      width: 128,
                      child: SessionThumbnail(
                        videoId: session.videoId,
                        kind: session.kind,
                      ),
                    ),
                    const SizedBox(width: AppSpace.s4),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        WholeWordText(
                          session.title,
                          style: textTheme.titleSmall,
                        ),
                        if (facts.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          MetadataLine(facts),
                        ],
                        if (source.isNotEmpty)
                          WholeWordText(source, style: textTheme.bodySmall),
                        if (sessionCount > 0)
                          _Fact(
                            icon: AppIcons.checkCircle,
                            color: colors.success,
                            text: completionLabel(sessionCount),
                          ),
                        if (badgeLabel case final badge?)
                          _Fact(
                            icon: AppIcons.motionCoach,
                            color: colors.movement,
                            text: badge,
                          ),
                      ],
                    ),
                  ),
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
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Icon(icon, color: color, size: scaledIconSize(context, 17)),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: WholeWordText(
              text,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
