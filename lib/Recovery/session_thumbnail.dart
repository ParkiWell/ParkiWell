import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'recovery_data.dart';

/// The still picture of a guided video, cropped to 16:9, with a mark that says
/// that it opens a video.
///
/// The crop removes the bars that YouTube adds to its 4:3 picture. Without a
/// picture the tile shows the glyph of the session kind. The title beside it
/// carries the meaning, so a screen reader skips the tile.
class SessionThumbnail extends StatelessWidget {
  final String videoId;
  final PracticeKind kind;
  final double width;

  const SessionThumbnail({
    super.key,
    required this.videoId,
    required this.kind,
    required this.width,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final placeholder = ColoredBox(
      color: colors.surfaceVariant,
      child: Center(
        child: Icon(kind.icon, size: 26, color: kind.colorOf(colors)),
      ),
    );

    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: width * 9 / 16,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.chip),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                sessionThumbnailUrl(videoId),
                fit: BoxFit.cover,
                // One pixel of the decoded picture for each one on the screen.
                // The full picture would take more memory than it can show.
                cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
                frameBuilder: (context, child, frame, wasSynchronous) {
                  if (wasSynchronous) return child;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      placeholder,
                      AnimatedOpacity(
                        opacity: frame == null ? 0 : 1,
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 240),
                        child: child,
                      ),
                    ],
                  );
                },
                errorBuilder: (_, _, _) => placeholder,
              ),
              const Positioned(right: 6, bottom: 6, child: _PlayMark()),
            ],
          ),
        ),
      ),
    );
  }
}

/// White on a dark disk, because the picture below it can have any color.
class _PlayMark extends StatelessWidget {
  const _PlayMark();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(color: Color(0xB3000000), shape: BoxShape.circle),
    child: SizedBox.square(
      dimension: 26,
      child: Padding(
        // The weight of the triangle is left of its middle.
        padding: EdgeInsets.only(left: 2),
        child: Icon(AppIcons.play, size: 13, color: Colors.white),
      ),
    ),
  );
}
