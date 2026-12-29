import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/modern_button.dart';
import '../widgets/silk.dart' show SilkPalette;

/// Doses that need a record now, for a `HeroSurface`: what they are, when they
/// were scheduled, and the buttons that record them. Home and Health share it.
class DoseToRecord extends StatelessWidget {
  /// Doses that share one scheduled time.
  final List<PlannedDose> doses;

  /// Builds the line with the scheduled time in the given style.
  final Widget Function(TextStyle? style) timing;

  /// True once the scheduled time has passed.
  final bool isNotRecorded;

  /// False on a page that already names the medication and its dose.
  final bool showName;
  final bool isSaving;
  final VoidCallback onTaken;

  /// Opens the other answers, such as skipped.
  final VoidCallback onMore;

  const DoseToRecord({
    super.key,
    required this.doses,
    required this.timing,
    required this.isNotRecorded,
    required this.onTaken,
    required this.onMore,
    this.showName = true,
    this.isSaving = false,
  });

  /// More names than this share one paragraph, so the button stays in view.
  static const int _maxTitles = 3;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final title = textTheme.headlineMedium?.copyWith(color: Colors.white);
    final line = textTheme.bodyLarge?.copyWith(color: Colors.white);
    final strong = line?.copyWith(fontWeight: FontWeight.w600);
    final names = [for (final dose in doses) dose.name];
    final summed = names.length > _maxTitles;
    final details = doses.length == 1 ? doses.single.details : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showName) ...[
          for (final name in summed ? ['${names.length} medications'] : names)
            Semantics(header: true, child: Text(name, style: title)),
          const SizedBox(height: AppSpace.s2),
          timing(strong),
          if (summed || details.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s1),
            Text(summed ? names.join(', ') : details, style: line),
          ],
        ] else
          Semantics(header: true, child: timing(title)),
        if (isNotRecorded) ...[
          const SizedBox(height: AppSpace.s2),
          Row(
            children: [
              Icon(AppIcons.circle, size: scaledIconSize(context, 18)),
              const SizedBox(width: AppSpace.s2),
              Expanded(child: Text('Not recorded', style: line)),
            ],
          ),
        ],
        const SizedBox(height: AppSpace.s6),
        ModernButton(
          text: switch (doses.length) {
            1 => 'Mark as taken',
            2 => 'Mark both as taken',
            final count => 'Mark all $count as taken',
          },
          isLoading: isSaving,
          backgroundColor: Colors.white,
          textColor: SilkPalette.card.deep,
          onPressed: onTaken,
        ),
        const SizedBox(height: AppSpace.s2),
        TextActionButton(
          text: 'Other recording options',
          color: Colors.white,
          onPressed: onMore,
        ),
      ],
    );
  }
}
