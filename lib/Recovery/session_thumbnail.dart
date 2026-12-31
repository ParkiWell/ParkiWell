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

  /// How long the video is, shown on the picture.
  final String? length;

  const SessionThumbnail({
    super.key,
    required this.videoId,
    required this.kind,
    required this.width,
    this.length,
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
              Positioned(right: 6, bottom: 6, child: _PlayMark(length: length)),
            ],
          ),
        ),
      ),
    );
  }
}

/// White on a dark ground, because the picture below it can have any color.
class _PlayMark extends StatelessWidget {
  final String? length;

  const _PlayMark({this.length});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xB3000000),
      borderRadius: BorderRadius.circular(AppRadius.pill),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: length == null ? 6 : 8),
      child: SizedBox(
        height: 26,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(AppIcons.play, size: 13, color: Colors.white),
            if (length case final length?) ...[
              const SizedBox(width: 5),
              Text(
                length,
                // The picture keeps its size, so its label grows only a little.
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.15),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Colors.white,
                  height: 1,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
