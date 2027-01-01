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
import 'medication_name.dart';

/// The doses of a day in time order.
///
/// A dose that needs a record has a button for it. A row opens the other
/// answers, and it is the only way to record a dose before its time, so that a
/// stray touch cannot mark the dose of tonight as taken.
class DoseList extends StatelessWidget {
  final List<PlannedDose> doses;

  /// The keys of the doses that a card on the same page asks for. They have no
  /// second button here.
  final Set<String> onCard;

  /// Hides the name on a screen that is about one medication.
  final bool showName;

  /// True while an answer settles. The check of a taken dose draws itself then,
  /// and its button keeps its room, so nothing moves under the finger.
  final bool isSettling;

  /// Rows above the first dose and under the last one, on the same surface.
  final List<Widget> headers;
  final List<Widget> footers;
  final ValueChanged<PlannedDose> onTaken;
  final ValueChanged<PlannedDose> onOpen;

  const DoseList({
    super.key,
    required this.doses,
    required this.onTaken,
    required this.onOpen,
    this.onCard = const {},
    this.showName = true,
    this.isSettling = false,
    this.headers = const [],
    this.footers = const [],
  });

  @override
  Widget build(BuildContext context) => GroupedSection(
    children: [
      ...headers,
      for (final (index, dose) in doses.indexed)
        _DoseRow(
          key: ValueKey('${dose.scheduleId}-${dose.slot}-$index'),
          dose: dose,
          isOnCard: onCard.contains(dose.key),
          showName: showName,
          sharesName: doses.any(
            (other) => other.name == dose.name && other.details != dose.details,
          ),
          isSettling: isSettling,
          onTaken: () => onTaken(dose),
          onOpen: () => onOpen(dose),
        ),
      ...footers,
    ],
  );
}

class _DoseRow extends StatefulWidget {
  final PlannedDose dose;
  final bool isOnCard;
  final bool showName;

  /// Whether another dose of the list has the same name and another strength.
  final bool sharesName;
  final bool isSettling;
  final VoidCallback onTaken;
  final VoidCallback onOpen;

  const _DoseRow({
    super.key,
    required this.dose,
    required this.isOnCard,
    required this.showName,
    required this.sharesName,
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
    final isLarge = usesLargeText(context);
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final phase = dose.phaseAt(now);
    final needsRecord = switch (phase) {
      DosePhase.due ||
      DosePhase.overdue ||
      DosePhase.anytime => !widget.isOnCard,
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
      if (dose.isUnscheduled) unscheduledDose,
      // The card asks for a record already, so "Scheduled" would sound as if
      // there was nothing to do.
      widget.isOnCard && dose.isOpen
          ? 'Not recorded yet'
          : doseStatus(context, dose, now),
      // Large text leaves the strength to the sheet of a dose that is still to
      // come, unless only the strength tells two doses apart.
      if (showName &&
          dose.isOpen &&
          dose.details.isNotEmpty &&
          (!isLarge || phase != DosePhase.later || widget.sharesName))
        dose.details,
    ];
    final timeText = time == null
        ? null
        : Text(
            time,
            style: (showName ? textTheme.bodyMedium : textTheme.titleSmall)
                ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          );
    final name = showName
        ? MedicationName(
            dose.name,
            style: textTheme.titleSmall,
            trailing: isLarge ? null : timeText,
          )
        : null;
    final status = FactsLine.lines(
      facts,
      style: textTheme.bodyMedium?.copyWith(
        color: dose.isTaken ? colors.medication : null,
      ),
    );
    final mark = DosePhaseMark(phase, animate: widget.isSettling);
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
                AppSpace.s2,
                AppSpace.s4,
                AppSpace.s4,
              ),
              child: ModernButton(
                isOutlined: true,
                text: 'Mark as taken',
                semanticLabel: markAsTakenFor(context, dose.name, slot),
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
              // The row ends above its button. A finger that misses the button
              // by a little then opens nothing.
              padding: const EdgeInsets.all(
                AppSpace.s4,
              ).copyWith(bottom: _hasRoomForButton ? AppSpace.s2 : null),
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
                            // The time stays on one line beside the mark.
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: timeText,
                              ),
                            ),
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
                            children: [?name ?? timeText, status],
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
