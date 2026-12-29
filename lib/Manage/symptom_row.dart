import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'day_words.dart';
import 'editLog.dart';
import 'severity_picker.dart';
import 'saved_symptom.dart';

/// One saved symptom on the page canvas. The whole row opens it.
class SymptomRow extends StatelessWidget {
  final SavedSymptom entry;

  /// Adds the day to the time, for a list that is not grouped by day.
  final bool showDay;

  const SymptomRow({super.key, required this.entry, this.showDay = false});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final at = entry.at;
    final when = [
      if (showDay || at == null) dayLabel(at, DateTime.now()),
      if (at != null) clockTime(context, at),
    ].join(', ');
    final note = entry.note;

    return Semantics(
      button: true,
      label: [entry.title, entry.severityLabel, when, ?note].join(', '),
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
                  SeverityMeter(severity: entry.severity),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 14,
                          children: [
                            Text(
                              entry.severityLabel,
                              style: textTheme.bodyMedium?.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                            Text(when, style: textTheme.bodyMedium),
                          ],
                        ),
                        if (note != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyMedium,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(AppIcons.forward, size: 18, color: colors.textTertiary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
