import 'package:flutter/material.dart';

import '../Recovery/recovery_data.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/practice_card.dart';

/// The guided video that comes next, for a person whose first priority is
/// speech. A movement video stands in for Motion Coach where that is not
/// available.
///
/// It shows the glyph of its kind and not the picture of the video, because that
/// would contact YouTube each time the app opens.
class VideoCard extends StatelessWidget {
  const VideoCard({
    super.key,
    required this.session,
    required this.onOpen,
    required this.onOpenAll,
    this.doneToday,
    this.progress,
    this.isFilled = false,
  });

  final GuidedSession session;
  final VoidCallback onOpen;

  /// Opens the list of all videos of this kind.
  final VoidCallback onOpenAll;

  /// Name of the session of this kind that was completed today.
  final String? doneToday;

  /// The state of the weekly goal for this kind.
  final Widget? progress;
  final bool isFilled;

  @override
  Widget build(BuildContext context) {
    final kind = session.kind;
    return PracticeCard(
      picture: Icon(
        kind.icon,
        size: scaledIconSize(context, 34),
        color: kind.colorOf(context.colors),
      ),
      title: '${kind.label} practice',
      next: session.title,
      facts: [
        if (session.lengthLabel case final length?) (AppIcons.clock, length),
      ],
      doneToday: doneToday,
      progress: progress,
      isFilled: isFilled,
      main: PracticeAction(
        'View video',
        onOpen,
        semanticLabel: 'View video, ${session.title}',
      ),
      other: PracticeAction(
        'All videos',
        onOpenAll,
        semanticLabel: 'All ${kind.label.toLowerCase()} videos',
      ),
    );
  }
}
