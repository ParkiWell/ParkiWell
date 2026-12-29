import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'liquid_glass.dart' show surfaceShadow;
import 'modern_button.dart';

/// Shows a centered guide over a blurred view of the screen behind it.
///
/// A tap outside the guide closes it, the same as the button. Increase
/// Contrast replaces the blur with a plain dark scrim.
Future<void> showGuideDialog(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String body,
  String? footnote,
}) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 240),
    pageBuilder: (ctx, _, _) {
      final colors = ctx.colors;
      final textTheme = Theme.of(ctx).textTheme;
      final solid = MediaQuery.highContrastOf(ctx);
      final radius = BorderRadius.circular(AppRadius.sheet);

      final guide = ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: surfaceShadow(ctx),
          ),
          child: Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(color: colors.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              // Long words need the width at the largest text sizes.
              padding: EdgeInsets.all(
                usesLargeText(ctx) ? AppSpace.s4 : AppSpace.s6,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The text scrolls when large type makes the guide taller
                  // than the screen. The button stays in view below it.
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(icon, color: colors.primary, size: 34),
                          const SizedBox(height: 14),
                          Semantics(
                            header: true,
                            child: WholeWordText(
                              title,
                              style: textTheme.headlineMedium,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            body,
                            style: textTheme.bodyLarge?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                          if (footnote != null) ...[
                            const SizedBox(height: 12),
                            Text(footnote, style: textTheme.bodyMedium),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  ModernButton(
                    text: 'Got it',
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final scrim = ColoredBox(
        color: Theme.of(
          ctx,
        ).colorScheme.scrim.withValues(alpha: solid ? 0.6 : 0.25),
        child: SafeArea(
          minimum: EdgeInsets.all(
            usesLargeText(ctx) ? AppSpace.s3 : AppSpace.s6,
          ),
          child: Center(
            // This detector absorbs taps on the guide, so only a tap
            // outside closes it.
            child: GestureDetector(
              onTap: () {},
              excludeFromSemantics: true,
              // Names the guide for a screen reader when it opens.
              child: Semantics(
                scopesRoute: true,
                namesRoute: true,
                explicitChildNodes: true,
                label: title,
                child: guide,
              ),
            ),
          ),
        ),
      );

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The button closes the guide for a screen reader.
        excludeFromSemantics: true,
        onTap: () => Navigator.of(ctx).pop(),
        child: solid
            ? scrim
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
                child: scrim,
              ),
      );
    },
    transitionBuilder: (ctx, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}
