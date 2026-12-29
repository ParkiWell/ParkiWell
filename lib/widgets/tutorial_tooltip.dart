import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'liquid_glass.dart';

/// The card that explains one step of the guided tour.
class TutorialTooltip extends StatefulWidget {
  final String title;
  final String description;
  final String actionLabel;
  final int currentStep;
  final int totalSteps;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  /// Null hides the Back button, as on the first step.
  final VoidCallback? onBack;

  const TutorialTooltip({
    super.key,
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.currentStep,
    required this.totalSteps,
    required this.onNext,
    required this.onSkip,
    this.onBack,
  });

  @override
  State<TutorialTooltip> createState() => _TutorialTooltipState();
}

class _TutorialTooltipState extends State<TutorialTooltip> {
  final ScrollController _bodyScroll = ScrollController();

  @override
  void dispose() {
    _bodyScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final title = widget.title;
    final description = widget.description;
    final actionLabel = widget.actionLabel;
    final currentStep = widget.currentStep;
    final totalSteps = widget.totalSteps;
    final onNext = widget.onNext;
    final onSkip = widget.onSkip;
    final onBack = widget.onBack;
    final textTheme = Theme.of(context).textTheme;
    final safeTotal = totalSteps <= 0 ? 1 : totalSteps;
    final safeStep = currentStep.clamp(1, safeTotal);
    final isLast = safeStep == safeTotal;
    // The title and step count stop growing at 1.6x, so the body text,
    // which carries the instruction, keeps the room.
    final titleScaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.6);

    return Semantics(
      container: true,
      liveRegion: true,
      child: Glass(
        borderRadius: BorderRadius.circular(28),
        // Close to opaque: the card carries body text over a dimmed screen.
        tint: colors.surface.withValues(alpha: 0.94),
        child: Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
            // The text scrolls inside the card and the buttons stay pinned
            // below it, so at the largest text sizes the buttons are always
            // on screen. The overlay bounds the card's height.
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  // A visible scrollbar tells the reader that more text
                  // follows when the card is short of room.
                  child: Scrollbar(
                    controller: _bodyScroll,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _bodyScroll,
                      padding: const EdgeInsets.only(right: 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Step $safeStep of $safeTotal',
                            textScaler: titleScaler,
                            style: textTheme.labelMedium?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                            child: LinearProgressIndicator(
                              minHeight: 5,
                              value: safeStep / safeTotal,
                              backgroundColor: colors.surfaceVariant,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                colors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Semantics(
                            header: true,
                            child: Text(
                              title,
                              textScaler: titleScaler,
                              style: textTheme.headlineSmall,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            description,
                            style: textTheme.bodyLarge?.copyWith(
                              color: colors.textSecondary,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                // OverflowBar stacks the two groups when large text makes
                // one row too narrow, and Wrap does the same inside a group.
                // Button labels stop growing at 2x so the body keeps most of
                // the card at the largest text sizes.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 2,
                  child: OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    overflowAlignment: OverflowBarAlignment.end,
                    overflowDirection: VerticalDirection.up,
                    overflowSpacing: 4,
                    spacing: 8,
                    children: [
                      if (!isLast)
                        TextButton(
                          onPressed: onSkip,
                          style: TextButton.styleFrom(
                            foregroundColor: colors.textSecondary,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: const Text('Skip tour'),
                        )
                      else
                        const SizedBox.shrink(),
                      Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          if (onBack != null)
                            TextButton(
                              onPressed: onBack,
                              child: const Text('Back'),
                            ),
                          FilledButton(
                            onPressed: onNext,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(104, 52),
                            ),
                            child: Text(actionLabel),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
