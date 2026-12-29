import 'package:flutter/material.dart';

import '../home/drawn_check.dart';
import '../theme/app_theme.dart';
import '../widgets/reveal.dart';

/// Confirms a save in the place of the form that was saved: a disc with a
/// check that draws itself, and what was recorded.
class SavedConfirmation extends StatelessWidget {
  final String title;
  final String? detail;

  const SavedConfirmation({super.key, required this.title, this.detail});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.gutter),
        child: Semantics(
          liveRegion: true,
          container: true,
          child: Column(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: colors.primary.withValues(alpha: 0.3),
                      blurRadius: 34,
                      offset: const Offset(0, 16),
                    ),
                  ],
                ),
                child: DrawnCheck(
                  size: 112,
                  fill: colors.primary,
                  mark: colors.textOnPrimary,
                  animate: true,
                ),
              ),
              const SizedBox(height: 28),
              Reveal(
                delay: const Duration(milliseconds: 90),
                duration: const Duration(milliseconds: 380),
                rise: 12,
                child: Column(
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: textTheme.headlineMedium,
                    ),
                    if (detail != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        detail!,
                        textAlign: TextAlign.center,
                        style: textTheme.bodyLarge?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
