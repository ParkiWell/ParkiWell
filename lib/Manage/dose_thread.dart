import 'package:flutter/material.dart';

import '../home/drawn_check.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';
import 'day_words.dart';
import 'medication_day.dart';

/// The doses of a day as beads on a thread, in time order.
///
/// Each bead is the button that marks its dose as taken, and it fills in
/// place. Rows never move after a tap, so a second tap from a tremor cannot
/// land on a different dose.
class DoseThread extends StatelessWidget {
  final List<PlannedDose> doses;

  /// Hides the name on a screen that is about one medication.
  final bool showName;

  /// Draws the check of a dose that turns to taken. False while a page
  /// opens, so that finished doses simply stand there.
  final bool animate;

  /// Stands under the last row, on the same surface.
  final Widget? footer;
  final ValueChanged<PlannedDose> onTaken;
  final ValueChanged<PlannedDose> onOpen;

  const DoseThread({
    super.key,
    required this.doses,
    required this.onTaken,
    required this.onOpen,
    this.showName = true,
    this.animate = false,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.hairline),
        boxShadow: surfaceShadow(context),
      ),
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              for (var i = 0; i < doses.length; i++)
                _DoseRow(
                  key: ValueKey('${doses[i].scheduleId}-${doses[i].slot}-$i'),
                  dose: doses[i],
                  showName: showName,
                  // The thread is solid between two recorded doses.
                  above: i == 0
                      ? null
                      : !doses[i].isOpen && !doses[i - 1].isOpen,
                  below: i == doses.length - 1
                      ? null
                      : !doses[i].isOpen && !doses[i + 1].isOpen,
                  animate: animate,
                  onTaken: () => onTaken(doses[i]),
                  onOpen: () => onOpen(doses[i]),
                ),
              ?footer,
            ],
          ),
        ),
      ),
    );
  }
}

class _DoseRow extends StatelessWidget {
  final PlannedDose dose;
  final bool showName;

  /// Whether the thread on that side is solid. Null draws none.
  final bool? above;
  final bool? below;
  final bool animate;
  final VoidCallback onTaken;
  final VoidCallback onOpen;

  const _DoseRow({
    super.key,
    required this.dose,
    required this.showName,
    required this.above,
    required this.below,
    required this.animate,
    required this.onTaken,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final time = doseTimeLabel(context, dose);
    final status = doseStatusLabel(context, dose);
    // Past 1.4x the time takes a line of its own, which leaves the full
    // width for a long medication name.
    final stacked =
        !showName || MediaQuery.textScalerOf(context).scale(10) > 14;
    final timeText = Text(
      time,
      style: textTheme.bodyLarge?.copyWith(
        fontWeight: showName ? FontWeight.w500 : FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return CustomPaint(
      painter: _ThreadPainter(
        above: above,
        below: below,
        done: colors.medication,
        open: colors.divider,
      ),
      child: Row(
        children: [
          const SizedBox(width: 10),
          _DoseBead(
            dose: dose,
            time: time,
            animate: animate,
            onTaken: onTaken,
            onOpen: onOpen,
          ),
          Expanded(
            child: Semantics(
              button: dose.canChange,
              label: [if (showName) dose.name, time, ?status].join(', '),
              hint: dose.canChange ? 'Opens this dose' : null,
              child: InkWell(
                onTap: dose.canChange ? onOpen : null,
                borderRadius: BorderRadius.circular(AppRadius.control),
                child: ExcludeSemantics(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 72),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 12, 22, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (showName)
                                  Text(
                                    dose.name,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                if (stacked) timeText,
                                if (status != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    status,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: dose.isTaken
                                          ? colors.medication
                                          : colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (!stacked) ...[
                            const SizedBox(width: 12),
                            timeText,
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const double _beadTarget = 60;
const double _beadSize = 32;

/// The round control of one dose. Empty means open, a check means taken,
/// and a bar means skipped.
class _DoseBead extends StatelessWidget {
  final PlannedDose dose;
  final String time;
  final bool animate;
  final VoidCallback onTaken;
  final VoidCallback onOpen;

  const _DoseBead({
    required this.dose,
    required this.time,
    required this.animate,
    required this.onTaken,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final phase = dose.phaseAt(DateTime.now());
    final waiting = phase == DosePhase.due || phase == DosePhase.overdue;

    return Semantics(
      button: dose.canChange,
      label: dose.isOpen
          ? 'Mark ${dose.name}, $time, as taken'
          : 'Change ${dose.name}, $time',
      child: InkResponse(
        onTap: !dose.canChange
            ? null
            : dose.isOpen
            ? onTaken
            : onOpen,
        radius: _beadTarget / 2,
        child: SizedBox.square(
          dimension: _beadTarget,
          child: Center(
            child: dose.isTaken
                ? DrawnCheck(
                    size: _beadSize,
                    fill: colors.medication,
                    mark: colors.textOnPrimary,
                    animate: animate,
                  )
                : Container(
                    width: _beadSize,
                    height: _beadSize,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.surface,
                      border: Border.all(
                        color: waiting ? colors.primary : colors.border,
                        width: waiting ? 3 : 2,
                      ),
                    ),
                    child: dose.isSkipped
                        ? Icon(
                            AppIcons.remove,
                            size: 16,
                            color: colors.textSecondary,
                          )
                        : null,
                  ),
          ),
        ),
      ),
    );
  }
}

class _ThreadPainter extends CustomPainter {
  final bool? above;
  final bool? below;
  final Color done;
  final Color open;

  const _ThreadPainter({
    required this.above,
    required this.below,
    required this.done,
    required this.open,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const x = 10 + _beadTarget / 2;
    const gap = _beadSize / 2 + 5;
    final middle = size.height / 2;
    void draw(bool solid, double from, double to) {
      if (to <= from) return;
      canvas.drawLine(
        Offset(x, from),
        Offset(x, to),
        Paint()
          ..color = solid ? done : open
          ..strokeWidth = 2.5,
      );
    }

    if (above case final solid?) draw(solid, 0, middle - gap);
    if (below case final solid?) draw(solid, middle + gap, size.height);
  }

  @override
  bool shouldRepaint(_ThreadPainter old) =>
      old.above != above ||
      old.below != below ||
      old.done != done ||
      old.open != open;
}

/// The planned time of a dose, or when it was recorded if it has no plan.
String doseTimeLabel(BuildContext context, PlannedDose dose) {
  final time = dose.slot ?? dose.record?.scheduledAt;
  if (time == null) return 'Any time';
  final clock = clockTime(context, time);
  return dayLabel(time, DateTime.now()) == 'Yesterday'
      ? 'Yesterday, $clock'
      : clock;
}

/// The answer of a recorded dose, or what helps with an open one. Null when
/// there is nothing to add to its name and time.
String? doseStatusLabel(BuildContext context, PlannedDose dose) {
  final record = dose.record;
  if (record != null) {
    if (!record.taken) return 'Skipped';
    final at = record.takenAt;
    return at == null ? 'Taken' : 'Taken at ${clockTime(context, at)}';
  }
  final slot = dose.slot;
  if (slot != null && slot.isBefore(DateTime.now())) return 'Not recorded';
  return dose.details.isEmpty ? null : dose.details;
}
