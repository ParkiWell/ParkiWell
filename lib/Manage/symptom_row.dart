import 'package:flutter/material.dart';

import '../services/saved_symptom.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/canvas_rows.dart' show RowChevron;
import 'editLog.dart';
import 'severity_picker.dart';

/// One saved symptom on the page canvas. The whole row opens it.
class SymptomRow extends StatelessWidget {
  final SavedSymptom entry;

  /// Adds the day to the time, for a list that is not grouped by day.
  final bool showDay;

  const SymptomRow({super.key, required this.entry, this.showDay = false});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final at = entry.at;
    final when = [
      if (showDay || at == null) shortDayLabel(at, DateTime.now()),
      if (at != null) clockTime(context, at),
    ].join(', ');
    final note = entry.note;
    final severity = entry.severity;

    return Semantics(
      button: true,
      label: [entry.title, severity.label, when, ?note].join(', '),
      hint: 'Opens this entry',
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.control),
        onTap: () {
          HapticUtils.lightImpact();
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => EditLogScreen(entryId: entry.id),
            ),
          );
        },
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  // Large text needs the width, and the words give the level.
                  if (!usesLargeText(context)) ...[
                    // The words of all rows start at one line, also beside an
                    // entry without a standard level.
                    SizedBox.fromSize(
                      size: SeverityMeter.size,
                      child: switch (severity.level) {
                        final level? => SeverityMeter(level),
                        null => null,
                      },
                    ),
                    const SizedBox(width: AppSpace.s4),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        WholeWordText(entry.title, style: textTheme.titleSmall),
                        const SizedBox(height: 2),
                        MetadataLine([severity.label, when]),
                        if (note != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            note,
                            maxLines: usesLargeText(context) ? 5 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyMedium,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpace.s3),
                  const RowChevron(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
