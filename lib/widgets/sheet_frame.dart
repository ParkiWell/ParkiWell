import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';

/// The frame of a bottom sheet: a grab handle, a title, scrolling content,
/// and an action that stays in view under it.
///
/// The content scrolls when large text or the keyboard makes the sheet
/// taller than the screen. With both at once the title and the action would
/// leave no room for the field being typed in. The sheet then keeps the height
/// it had without the keyboard and scrolls as a whole.
class SheetFrame extends StatelessWidget {
  final String title;
  final String? description;
  final Widget child;
  final Widget? action;

  const SheetFrame({
    super.key,
    required this.title,
    required this.child,
    this.description,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    // Clears the keyboard, or the home indicator when it is closed.
    final bottom = math.max(keyboard, media.viewPadding.bottom);

    final sheet = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 40,
            height: 5,
            decoration: BoxDecoration(
              color: colors.border,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
          ),
        ),
        const SizedBox(height: AppSpace.s6),
        Semantics(
          header: true,
          child: Text(
            title,
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 2),
            style: textTheme.headlineSmall,
          ),
        ),
        if (description != null) ...[
          const SizedBox(height: AppSpace.s2),
          Text(
            description!,
            style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
          ),
        ],
        const SizedBox(height: AppSpace.card),
        Flexible(child: child),
        if (action != null) ...[const SizedBox(height: AppSpace.card), action!],
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.gutter,
        AppSpace.s3,
        AppSpace.gutter,
        bottom + AppSpace.s4,
      ),
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          primary: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  box.maxHeight + (usesLargeText(context) ? keyboard : 0),
            ),
            child: sheet,
          ),
        ),
      ),
    );
  }
}
