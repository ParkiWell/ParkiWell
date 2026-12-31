import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/liquid_glass.dart' show raisedDecoration;
import '../widgets/modern_button.dart';
import 'recovery_data.dart';
import 'session_thumbnail.dart';

/// The guided video to start with: its picture, its name, and one button.
///
/// The picture and the text open the same page as the button, so a finger that
/// misses the button by a little still gets there.
class SuggestedVideoCard extends StatelessWidget {
  const SuggestedVideoCard({
    super.key,
    required this.session,
    required this.onOpen,
  });

  final GuidedSession session;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    final kind = 'Suggested ${session.kind.label.toLowerCase()} video';
    final title = Semantics(
      header: true,
      label: '$kind, ${session.title}',
      excludeSemantics: true,
      child: WholeWordText(
        session.title,
        style: textTheme.titleLarge,
        maxHeight: MediaQuery.sizeOf(context).height * 0.17,
      ),
    );
    final button = ModernButton(
      text: 'View video',
      semanticLabel: 'View video, ${session.title}',
      trailingIcon: AppIcons.forward,
      onPressed: onOpen,
    );
    final label = ExcludeSemantics(
      child: WholeWordText(kind, style: textTheme.bodyMedium),
    );
    final length = [
      if (session.minutes case final minutes?)
        Text(minutesLabel(minutes), style: textTheme.bodyMedium),
    ];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // The button is the same action for a screen reader.
      excludeFromSemantics: true,
      onTap: () {
        HapticUtils.lightImpact();
        onOpen();
      },
      child: DecoratedBox(
        decoration: raisedDecoration(context),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            // Large text starts with the name and the button, so both are in the
            // first view of a small phone.
            children: large
                ? [
                    title,
                    const SizedBox(height: AppSpace.s3),
                    button,
                    const SizedBox(height: AppSpace.s4),
                    label,
                    ...length,
                  ]
                : [
                    Row(
                      children: [
                        SessionThumbnail(
                          videoId: session.videoId,
                          kind: session.kind,
                          width: 116,
                        ),
                        const SizedBox(width: AppSpace.s4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [label, title, ...length],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.s4),
                    button,
                  ],
          ),
        ),
      ),
    );
  }
}
