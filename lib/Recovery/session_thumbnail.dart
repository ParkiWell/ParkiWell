import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'recovery_data.dart';

/// The still picture of a guided video, cropped to 16:9.
///
/// The crop removes the bars that YouTube adds to its 4:3 picture. Without a
/// picture the tile shows the glyph of the session kind. The title beside it
/// carries the meaning, so a screen reader skips the tile.
class SessionThumbnail extends StatelessWidget {
  final String videoId;
  final PracticeKind kind;
  final double borderRadius;

  /// Fill behind the picture. The default suits a page or a white surface.
  final Color? background;
  final Color? glyphColor;

  const SessionThumbnail({
    super.key,
    required this.videoId,
    required this.kind,
    this.borderRadius = AppRadius.chip,
    this.background,
    this.glyphColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final placeholder = ColoredBox(
      color: background ?? colors.surfaceVariant,
      child: Center(
        child: Icon(
          kind.icon,
          size: 26,
          color: glyphColor ?? kind.colorOf(colors),
        ),
      ),
    );

    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Image.network(
            sessionThumbnailUrl(videoId),
            fit: BoxFit.cover,
            // Decodes near the size on screen, not at the full 480 pixels.
            cacheWidth: 420,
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
        ),
      ),
    );
  }
}
