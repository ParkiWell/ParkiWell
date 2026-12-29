import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show scaledIconSize;

/// A section title on the page canvas.
class CanvasHeading extends StatelessWidget {
  final String title;

  const CanvasHeading({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: WholeWordText(
        title,
        style: Theme.of(context).textTheme.titleLarge,
      ),
    );
  }
}

/// A row that sits on the page canvas with no surface of its own.
class CanvasRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;

  /// Sits at the trailing edge. Null shows a chevron there, unless [chevron]
  /// is false.
  final Widget? trailing;
  final bool chevron;
  final bool destructive;
  final VoidCallback onTap;

  /// Replaces the title and subtitle for a screen reader.
  final String? semanticLabel;

  const CanvasRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.trailing,
    this.chevron = true,
    this.destructive = false,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    // Large text needs the width of the leading mark. The title carries the
    // meaning without it.
    final showLeading = leading != null && scaler.scale(1) <= 1.7;

    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      onTap: semanticLabel == null ? null : onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () {
            HapticUtils.lightImpact();
            onTap();
          },
          borderRadius: BorderRadius.circular(AppRadius.control),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  if (showLeading) ...[leading!, const SizedBox(width: 16)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        WholeWordText(
                          title,
                          style: textTheme.titleSmall?.copyWith(
                            color: destructive ? context.colors.error : null,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(subtitle!, style: textTheme.bodyMedium),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null ||
                      (chevron && rowsShowChevron(context))) ...[
                    const SizedBox(width: 12),
                    trailing ?? const RowChevron(),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether rows have room for a chevron. At the largest text sizes a word
/// such as "Medications" needs the full width of the row.
bool rowsShowChevron(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) <= 24;

/// The mark of a row that opens another page of the app.
class RowChevron extends StatelessWidget {
  const RowChevron({super.key});

  @override
  Widget build(BuildContext context) => rowsShowChevron(context)
      ? Icon(
          AppIcons.forward,
          size: scaledIconSize(context, 18),
          color: context.colors.textTertiary,
        )
      : const SizedBox.shrink();
}
