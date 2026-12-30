import 'package:flutter/material.dart';

import '../home/dose_words.dart';
import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show GroupedSection;
import '../widgets/modern_button.dart';
import '../widgets/smooth_size.dart';
import 'dose_mark.dart';
import 'medication_day.dart';

/// The doses of a day in time order.
///
/// A dose that needs a record has a button for it. A row opens the other
/// answers, and it is the only way to record a dose before its time, so that a
/// stray touch cannot mark the dose of tonight as taken.
class DoseList extends StatelessWidget {
  final List<PlannedDose> doses;

  /// Hides the name on a screen that is about one medication.
  final bool showName;

  /// True while an answer settles. The check of a taken dose draws itself then,
  /// and its button keeps its room, so nothing moves under the finger.
  final bool isSettling;

  /// Stands under the last row, on the same surface.
  final Widget? footer;
  final ValueChanged<PlannedDose> onTaken;
  final ValueChanged<PlannedDose> onOpen;

  const DoseList({
    super.key,
    required this.doses,
    required this.onTaken,
    required this.onOpen,
    this.showName = true,
    this.isSettling = false,
    this.footer,
  });

  @override
  Widget build(BuildContext context) => GroupedSection(
    children: [
      for (final (index, dose) in doses.indexed)
        _DoseRow(
          key: ValueKey('${dose.scheduleId}-${dose.slot}-$index'),
          dose: dose,
          isAdditional: isAdditionalDose(dose, doses),
          showName: showName,
          isSettling: isSettling,
          onTaken: () => onTaken(dose),
          onOpen: () => onOpen(dose),
        ),
      ?footer,
    ],
  );
}

class _DoseRow extends StatefulWidget {
  final PlannedDose dose;
  final bool isAdditional;
  final bool showName;
  final bool isSettling;
  final VoidCallback onTaken;
  final VoidCallback onOpen;

  const _DoseRow({
    super.key,
    required this.dose,
    required this.isAdditional,
    required this.showName,
    required this.isSettling,
    required this.onTaken,
    required this.onOpen,
  });

  @override
  State<_DoseRow> createState() => _DoseRowState();
}

class _DoseRowState extends State<_DoseRow> {
  /// Whether the button is there, or was until the last answer.
  bool _hasRoomForButton = false;

  @override
  Widget build(BuildContext context) {
    final dose = widget.dose;
    final showName = widget.showName;
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final phase = dose.phaseAt(now);
    final needsRecord = switch (phase) {
      DosePhase.due || DosePhase.overdue || DosePhase.anytime => true,
      DosePhase.taken || DosePhase.skipped || DosePhase.later => false,
    };
    _hasRoomForButton = needsRecord || (_hasRoomForButton && widget.isSettling);

    final slot = dose.slot;
    final time = slot != null
        ? clockTime(context, slot)
        : dose.isOpen
        ? 'Any time today'
        : null;
    final facts = [
      if (slot != null && !DateUtils.isSameDay(slot, now))
        shortDayLabel(slot, now),
      if (widget.isAdditional) 'Additional dose',
      doseStatus(context, dose, now),
      if (showName && dose.isOpen && dose.details.isNotEmpty) dose.details,
    ];
    final timeText = time == null
        ? null
        : Text(
            time,
            style: (showName ? textTheme.bodyMedium : textTheme.titleSmall)
                ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          );
    final name = showName
        ? WholeWordText(dose.name, style: textTheme.titleSmall)
        : null;
    final status = MetadataLine(
      facts,
      style: textTheme.bodyMedium?.copyWith(
        color: dose.isTaken ? colors.medication : null,
      ),
    );
    final mark = DosePhaseMark(phase, animate: widget.isSettling);
    final isLarge = usesLargeText(context);
    const gap = AppSpace.s3;
    final button = !_hasRoomForButton
        ? const SizedBox(width: double.infinity)
        : Visibility.maintain(
            visible: needsRecord,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                isLarge
                    ? AppSpace.s4
                    : AppSpace.s4 + DosePhaseMark.extentOf(context) + gap,
                0,
                AppSpace.s4,
                AppSpace.s4,
              ),
              child: ModernButton.tinted(
                text: 'Mark as taken',
                semanticLabel: 'Mark ${dose.name}, $time, as taken',
                onPressed: widget.onTaken,
              ),
            ),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: [if (showName) dose.name, ?time, ...facts].join(', '),
          hint: 'Opens the options for this dose',
          onTap: widget.onOpen,
          excludeSemantics: true,
          child: InkWell(
            onTap: widget.onOpen,
            child: Container(
              constraints: const BoxConstraints(minHeight: AppSpace.row),
              padding: const EdgeInsets.all(AppSpace.s4),
              alignment: AlignmentDirectional.centerStart,
              // With large text the mark and the time stand above the words,
              // which then have the full width for a long name.
              child: isLarge
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            mark,
                            const SizedBox(width: gap),
                            Expanded(child: timeText ?? const SizedBox()),
                          ],
                        ),
                        const SizedBox(height: AppSpace.s1),
                        ?name,
                        status,
                      ],
                    )
                  : Row(
                      children: [
                        mark,
                        const SizedBox(width: gap),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (name == null)
                                ?timeText
                              else if (timeText == null)
                                name
                              else
                                AdaptiveRow(
                                  stackedGap: 0,
                                  trailing: timeText,
                                  child: name,
                                ),
                              status,
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        SmoothSize(child: button),
      ],
    );
  }
}
