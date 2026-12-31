import 'package:flutter/material.dart';

import '../services/saved_symptom.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/canvas_rows.dart' show RowChevron;
import '../widgets/liquid_glass.dart' show surfaceDecoration;
import '../widgets/page_scroll.dart' show bringClearOfMessage;
import '../widgets/sheet_frame.dart';
import 'editLog.dart';
import 'severity_picker.dart';

/// The symptoms that were logged together, under the time that they share. Each
/// row opens its own entry. A note that all of them have is shown once.
class SymptomMomentCard extends StatelessWidget {
  final SymptomMoment moment;

  /// Adds the day to the time, for a list that is not grouped by day.
  final bool showsDay;

  /// Runs before an entry opens, for a sheet that has to close first.
  final VoidCallback? beforeOpen;

  const SymptomMomentCard(
    this.moment, {
    super.key,
    this.showsDay = false,
    this.beforeOpen,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final SymptomMoment(:at, :entries) = moment;
    final when = [
      if (showsDay || at == null) shortDayLabel(at, DateTime.now()),
      if (at != null) clockTime(context, at),
    ].join(', ');
    final notes = {for (final entry in entries) entry.note};
    final shared = notes.length == 1 ? notes.single : null;
    return DecoratedBox(
      decoration: surfaceDecoration(context),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(AppRadius.card),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.card,
                AppSpace.s3,
                AppSpace.card,
                0,
              ),
              child: ExcludeSemantics(
                child: Text(
                  when,
                  style: textTheme.bodyMedium?.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            ),
            for (final (index, entry) in entries.indexed) ...[
              if (index > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: AppSpace.card,
                  endIndent: AppSpace.card,
                  color: context.colors.divider,
                ),
              _EntryRow(
                key: ValueKey(entry.id),
                entry: entry,
                when: when,
                showsNote: shared == null,
                onTap: () async {
                  HapticUtils.lightImpact();
                  final navigator = Navigator.of(context);
                  beforeOpen?.call();
                  final isChanged = await _openEntry(navigator, entry);
                  if ((isChanged ?? false) && context.mounted) {
                    bringClearOfMessage(() => context);
                  }
                },
              ),
            ],
            if (shared != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.card,
                  0,
                  AppSpace.card,
                  AppSpace.s4,
                ),
                // Each row says the note to a screen reader.
                child: ExcludeSemantics(child: _Note(shared)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;

  const _Note(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: usesLargeText(context) ? 5 : 2,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodyMedium,
  );
}

class _EntryRow extends StatelessWidget {
  final SavedSymptom entry;
  final String when;
  final bool showsNote;
  final VoidCallback onTap;

  const _EntryRow({
    super.key,
    required this.entry,
    required this.when,
    required this.showsNote,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final note = entry.note;
    final severity = entry.severity;
    return Semantics(
      button: true,
      label: [entry.title, severity.label, when, ?note].join(', '),
      hint: 'Opens this entry',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpace.row),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.card,
              vertical: AppSpace.s2,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WholeWordText(entry.title, style: textTheme.titleSmall),
                      WholeWordText(
                        severity.label,
                        style: textTheme.bodyMedium,
                      ),
                      if (showsNote && note != null) ...[
                        const SizedBox(height: AppSpace.hair),
                        _Note(note),
                      ],
                    ],
                  ),
                ),
                // Large text needs the width, and the words give the level.
                if (severity.level case final level?
                    when !usesLargeText(context)) ...[
                  const SizedBox(width: AppSpace.s3),
                  SeverityMeter(level),
                ],
                const SizedBox(width: AppSpace.s3),
                const RowChevron(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool?> _openEntry(NavigatorState navigator, SavedSymptom entry) =>
    navigator.push(
      MaterialPageRoute<bool>(builder: (_) => EditLogScreen(entryId: entry.id)),
    );

/// Opens the entry of [moment], or a list of its entries when there are several.
void openSymptomMoment(BuildContext context, SymptomMoment moment) {
  HapticUtils.lightImpact();
  if (moment.entries case [final only]) {
    _openEntry(Navigator.of(context), only);
    return;
  }
  showAppSheet<void>(
    context: context,
    builder: (sheet) => SheetFrame(
      title: '${moment.entries.length} symptoms',
      child: SingleChildScrollView(
        child: SymptomMomentCard(
          moment,
          showsDay: true,
          beforeOpen: Navigator.of(sheet).pop,
        ),
      ),
    ),
  );
}
