import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The frame of a bottom sheet: a grab handle, a title, scrolling content,
/// and an action that stays in view under it.
///
/// The content scrolls when large text or the keyboard makes the sheet
/// taller than the screen.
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
    // Clears the keyboard, or the home indicator when it is closed.
    final bottom = math.max(
      MediaQuery.viewInsetsOf(context).bottom,
      MediaQuery.viewPaddingOf(context).bottom,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.gutter,
        12,
        AppSpace.gutter,
        bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                color: colors.border,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Semantics(
            header: true,
            child: Text(
              title,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.5),
              style: textTheme.headlineSmall,
            ),
          ),
          if (description != null) ...[
            const SizedBox(height: 8),
            Text(
              description!,
              style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: 20),
          Flexible(child: child),
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    );
  }
}
