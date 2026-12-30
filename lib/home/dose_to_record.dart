import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/modern_button.dart';
import '../widgets/silk.dart' show SilkPalette;
import 'dose_sheet.dart' show markAsTakenLabel;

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

  /// More names than this get a title with their number and a compact list, so
  /// the button stays near.
  static const int _maxTitles = 3;

  static const String _notRecorded = 'Not recorded';

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    final title = (large ? textTheme.titleLarge : textTheme.headlineMedium)
        ?.copyWith(color: Colors.white);
    final line = textTheme.bodyLarge?.copyWith(color: Colors.white);
    final strong = line?.copyWith(fontWeight: FontWeight.w600);
    final summed = doses.length > _maxTitles;
    final hasDetails = doses.any((dose) => dose.details.isNotEmpty);
    // The strength of a single dose can follow the button. Two medications with
    // one time need theirs before it, because the strength can be all that tells
    // them apart.
    final detailsLast = large && doses.length == 1;

    final names = [
      if (summed)
        Semantics(
          header: true,
          child: WholeWordText('${doses.length} medications', style: title),
        )
      else
        for (final (index, dose) in doses.indexed) ...[
          if (index > 0 && hasDetails) const SizedBox(height: AppSpace.s2),
          Semantics(
            header: true,
            child: WholeWordText(dose.name, style: title),
          ),
          if (dose.details.isNotEmpty && !detailsLast)
            Text(dose.details, style: line),
        ],
      SizedBox(height: large ? 0 : AppSpace.s2),
      if (isNotRecorded && !large)
        Wrap(
          spacing: AppSpace.s3,
          children: [
            timing(strong),
            Text(_notRecorded, style: line),
          ],
        )
      else
        timing(strong),
      if (summed) ...[
        const SizedBox(height: AppSpace.s2),
        for (final dose in doses)
          WholeWordText(
            dose.details.isEmpty ? dose.name : '${dose.name}, ${dose.details}',
            style: line,
          ),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showName)
          ...names
        else
          Semantics(header: true, child: timing(title)),
        if (isNotRecorded && !large && !showName)
          Text(_notRecorded, style: line),
        SizedBox(height: large ? AppSpace.s2 : AppSpace.s6),
        ModernButton(
          text: markAsTakenLabel(doses.length, doses.length),
          isLoading: isSaving,
          backgroundColor: Colors.white,
          textColor: SilkPalette.card.deep,
          prefersOneLine: true,
          onPressed: onTaken,
        ),
        const SizedBox(height: AppSpace.s2),
        TextActionButton(
          text: 'Taken earlier or skipped',
          color: Colors.white,
          onPressed: onMore,
        ),
        if (showName && detailsLast && hasDetails) ...[
          const SizedBox(height: AppSpace.s2),
          Text(doses.single.details, style: line),
        ],
        if (isNotRecorded && large) ...[
          const SizedBox(height: AppSpace.s2),
          Text(_notRecorded, style: line),
        ],
      ],
    );
  }
}
