import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/modern_button.dart';
import '../widgets/silk.dart' show SilkPalette;
import 'dose_sheet.dart' show markAsTakenLabel;
import 'dose_words.dart' show doseNames;

/// Doses that need a record now, for a `HeroSurface`: what they are, when they
/// were scheduled, and the buttons that record them. Home and Health share it.
///
/// The name, the strength, the time, and the status always stand above the
/// buttons, so nobody confirms a dose before reading which one it is.
class DoseToRecord extends StatelessWidget {
  /// Doses that share one scheduled time.
  final List<PlannedDose> doses;

  /// Builds the line with the scheduled time in the given style.
  final Widget Function(TextStyle? style) timing;

  /// "Not recorded yet". Null until the scheduled time has passed.
  final String? status;

  /// The small form, which takes about half the height. See [fitsCompact].
  final bool isCompact;

  /// False on a page that already names the medication and its dose.
  final bool showName;
  final bool isSaving;
  final VoidCallback onTaken;

  /// Opens the other answers, such as skipped.
  final VoidCallback onMore;

  /// Opens the page of the medication from its name, its strength, and its time.
  /// With several names, nothing would tell which one a finger meant.
  final ValueChanged<PlannedDose>? onOpenMedication;

  const DoseToRecord({
    super.key,
    required this.doses,
    required this.timing,
    required this.status,
    required this.onTaken,
    required this.onMore,
    this.onOpenMedication,
    this.isCompact = false,
    this.showName = true,
    this.isSaving = false,
  });

  /// More names than this get a title with their number and a compact list, so
  /// the button stays near.
  static const int _maxTitles = 3;

  /// Whether the small form has room for [doses]. One tap answers for all of
  /// them, so more than two need the large one, where every name is easy to read.
  static bool fitsCompact(List<PlannedDose> doses) => doses.length <= 2;

  static EdgeInsets paddingOf(BuildContext context, {bool isCompact = false}) =>
      isCompact || usesLargeText(context)
      ? const EdgeInsets.all(AppSpace.s4)
      : const EdgeInsets.fromLTRB(
          AppSpace.card,
          AppSpace.s6,
          AppSpace.card,
          AppSpace.s4,
        );

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    final title =
        (large || isCompact ? textTheme.titleLarge : textTheme.headlineMedium)
            ?.copyWith(color: Colors.white);
    final line = textTheme.bodyLarge?.copyWith(
      color: Colors.white,
      // Lines of large text need less room between them.
      height: large ? 1.2 : null,
    );
    final strong = line?.copyWith(fontWeight: FontWeight.w600);
    final status = this.status;
    final open = onOpenMedication;

    // With large text the time and the status have a line each.
    final when = large
        ? [timing(strong), if (status != null) Text(status, style: line)]
        : [
            Wrap(
              spacing: AppSpace.s3,
              children: [
                timing(strong),
                if (status != null) Text(status, style: line),
              ],
            ),
          ];
    final button = ModernButton(
      text: markAsTakenLabel(doses.length, doses.length),
      isLoading: isSaving,
      backgroundColor: Colors.white,
      textColor: SilkPalette.card.deep,
      prefersOneLine: true,
      onPressed: onTaken,
    );
    final more = TextActionButton(
      text: 'Other options',
      semanticLabel: 'Other options for ${doseNames(doses)}',
      color: Colors.white,
      onPressed: onMore,
    );
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!showName) ...[
          Semantics(header: true, child: timing(title)),
          if (status != null) Text(status, style: line),
        ] else if (isCompact && !large) ...[
          ...when,
          const SizedBox(height: AppSpace.hair),
          ..._names(context, title, line),
        ] else ...[
          ..._names(context, title, line),
          SizedBox(height: large ? 0 : AppSpace.s2),
          ...when,
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The text stops growing where it would push the button below it out of
        // the first view.
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: MediaQuery.sizeOf(context).height < 700 ? 1.8 : 2.4,
          child: open == null || !showName || doses.length > 1
              ? facts
              // The name alone would be too low for a finger, and more room
              // around it would move the page after an answer.
              : MergeSemantics(
                  child: Semantics(
                    button: true,
                    hint: 'Opens this medication',
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () => open(doses.single),
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                        child: facts,
                      ),
                    ),
                  ),
                ),
        ),
        SizedBox(
          height: large
              ? AppSpace.s2
              : isCompact
              ? AppSpace.s3
              : AppSpace.s6,
        ),
        if (isCompact && !large)
          AdaptiveRow(
            gap: AppSpace.s2,
            stretchTrailing: true,
            trailing: more,
            child: SizedBox(width: double.infinity, child: button),
          )
        else ...[
          button,
          const SizedBox(height: AppSpace.s2),
          more,
        ],
      ],
    );
  }

  List<Widget> _names(BuildContext context, TextStyle? title, TextStyle? line) {
    if (doses.length > _maxTitles) {
      return [
        Semantics(
          header: true,
          child: WholeWordText('${doses.length} medications', style: title),
        ),
        for (final dose in doses)
          WholeWordText(
            dose.details.isEmpty ? dose.name : '${dose.name}, ${dose.details}',
            style: line,
          ),
      ];
    }
    final hasDetails = doses.any((dose) => dose.details.isNotEmpty);
    return [
      for (final (index, dose) in doses.indexed) ...[
        if (index > 0 && hasDetails) const SizedBox(height: AppSpace.s2),
        Semantics(header: true, child: WholeWordText(dose.name, style: title)),
        if (dose.details.isNotEmpty) Text(dose.details, style: line),
      ],
    ];
  }
}
