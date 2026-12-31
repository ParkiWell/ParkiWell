import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show scaledIconSize;
import 'liquid_glass.dart' show surfaceDecoration;

enum StatusTone {
  neutral,

  /// Finished or in order.
  done,

  /// Needs the person's attention.
  attention,
}

/// The state of something that matters now: a short title, supporting lines,
/// and at most two actions.
///
/// The surface is neutral. An icon and the words carry the state, and color
/// only supports them.
class StatusCard extends StatelessWidget {
  const StatusCard({
    super.key,
    required this.title,
    this.lines = const [],
    this.tone = StatusTone.neutral,
    this.icon,
    this.actions = const [],
    this.leadsWithActions = false,
    this.isLive = false,
  });

  final String title;
  final List<String> lines;
  final StatusTone tone;

  /// Replaces the icon of [tone].
  final IconData? icon;

  /// Full width buttons, the main one first.
  final List<Widget> actions;

  /// At large text, puts [actions] between the title and [lines]. The lines can
  /// fill several screens there, and the button would be out of sight. Leave it
  /// off when a person has to read the lines before they answer.
  final bool leadsWithActions;

  /// Announces a change of the content to a screen reader.
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final strong = MediaQuery.highContrastOf(context);
    final (IconData? mark, Color color) = switch (tone) {
      StatusTone.neutral => (icon, colors.primary),
      StatusTone.done => (icon ?? AppIcons.checkCircle, colors.success),
      StatusTone.attention => (icon ?? AppIcons.warning, colors.warning),
    };
    final large = usesLargeText(context);
    final leads = large && leadsWithActions && actions.isNotEmpty;
    final heading = Semantics(
      container: !isLive,
      header: true,
      child: WholeWordText(title, style: textTheme.titleLarge),
    );
    final state = mark == null
        ? null
        : Icon(mark, size: scaledIconSize(context, 26), color: color);
    // The title is a heading of its own. A live card is announced as a whole, so
    // its words stay together.
    final explanation = Semantics(
      container: !isLive,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines) ...[
            const SizedBox(height: AppSpace.s1),
            WholeWordText(line, style: textTheme.bodyMedium),
          ],
        ],
      ),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpace.card),
      decoration: surfaceDecoration(
        context,
        // A warning never looks weaker than an ordinary card.
        edge: tone == StatusTone.attention
            ? colors.warning.withValues(alpha: strong ? 1 : 0.55)
            : null,
        edgeWidth: tone == StatusTone.attention && strong ? AppEdge.strong : 1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            liveRegion: isLive,
            child: large
                // The lines need the width of the icon.
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (state != null) ...[
                            state,
                            const SizedBox(width: AppSpace.s2),
                          ],
                          Expanded(child: heading),
                        ],
                      ),
                      if (!leads && lines.isNotEmpty) explanation,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (state != null) ...[
                        state,
                        const SizedBox(width: AppSpace.s3),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            heading,
                            if (!leads && lines.isNotEmpty) explanation,
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          for (final (int index, Widget action) in actions.indexed) ...[
            SizedBox(height: index == 0 ? AppSpace.s4 : AppSpace.s2),
            action,
          ],
          if (leads && lines.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s3),
            explanation,
          ],
        ],
      ),
    );
  }
}
