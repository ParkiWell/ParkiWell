import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/modern_button.dart';
import 'dose_recorder.dart';
import 'dose_words.dart';
import 'home_clock.dart';

/// What the person chose in the dose sheet.
class DoseAnswer {
  /// The doses the answer is about.
  final List<PlannedDose> doses;
  final DoseMark mark;

  /// When the dose was taken. Null means now.
  final DateTime? takenAt;

  /// True for one more dose of a medication without set times.
  final bool another;

  const DoseAnswer(this.doses, this.mark, {this.takenAt, this.another = false});

  /// The doses to record. One more dose is a new record, so it leaves the old
  /// one behind.
  List<PlannedDose> get toRecord => !another
      ? doses
      : [
          for (final dose in doses)
            PlannedDose(
              scheduleId: dose.scheduleId,
              name: dose.name,
              details: dose.details,
            ),
        ];
}

/// Asks what happened with [doses], which share one time and one state.
/// Returns null when the sheet closes without an answer.
Future<DoseAnswer?> showDoseSheet(
  BuildContext context,
  List<PlannedDose> doses, {
  required VoidCallback onOpenMedications,
  required DateTime now,
}) {
  HapticUtils.lightImpact();
  return showModalBottomSheet<DoseAnswer>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    clipBehavior: Clip.antiAlias,
    builder: (context) => _DoseSheet(
      doses: doses,
      now: now,
      onOpenMedications: onOpenMedications,
    ),
  );
}

class _DoseSheet extends StatefulWidget {
  final List<PlannedDose> doses;
  final DateTime now;
  final VoidCallback onOpenMedications;

  const _DoseSheet({
    required this.doses,
    required this.now,
    required this.onOpenMedications,
  });

  @override
  State<_DoseSheet> createState() => _DoseSheetState();
}

class _DoseSheetState extends State<_DoseSheet> {
  /// The doses to answer for. It starts with the whole group, and the person
  /// can pick one of them.
  late List<PlannedDose> _doses = widget.doses;

  PlannedDose get _dose => _doses.first;

  List<String> _facts(BuildContext context) => [
    // The time of the record already places a dose without a set time.
    if (_dose.slot != null || _dose.isOpen)
      scheduledLabel(context, _dose.slot, widget.now),
    if (_dose.phaseAt(widget.now) case != DosePhase.due && != DosePhase.later)
      doseStatus(context, _dose, widget.now),
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.gutter,
          AppSpace.s1,
          AppSpace.gutter,
          AppSpace.card,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                _doses.map((dose) => dose.name).join(', '),
                style: textTheme.headlineSmall,
              ),
            ),
            const SizedBox(height: AppSpace.s2),
            MetadataLine(_facts(context), style: textTheme.bodyLarge),
            if (_doses.length == 1 && _dose.details.isNotEmpty) ...[
              const SizedBox(height: AppSpace.s1),
              Text(_dose.details, style: textTheme.bodyMedium),
            ],
            const SizedBox(height: AppSpace.s6),
            if (_dose.canChange) ..._answers(context),
            if (_doses.length > 1) ...[
              const SizedBox(height: AppSpace.s3),
              const CanvasHeading(title: 'Record one medication'),
              for (final dose in _doses)
                CanvasRow(
                  title: dose.name,
                  subtitle: dose.details.isEmpty ? null : dose.details,
                  onTap: () => setState(() => _doses = [dose]),
                ),
              const SizedBox(height: AppSpace.s2),
            ],
            TextActionButton(
              text: 'View all medications',
              onPressed: () {
                Navigator.pop(context);
                widget.onOpenMedications();
              },
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _answers(BuildContext context) {
    final record = _dose.record;
    final slot = _dose.slot;

    Widget option(
      String text,
      DoseMark mark, {
      bool isMain = false,
      DateTime? takenAt,
      bool another = false,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.s3),
      child: ModernButton(
        text: text,
        isOutlined: !isMain,
        onPressed: () => Navigator.pop(
          context,
          DoseAnswer(_doses, mark, takenAt: takenAt, another: another),
        ),
      ),
    );

    if (record == null) {
      final late = _dose.phaseAt(widget.now) == DosePhase.overdue;
      return [
        option(
          late ? 'Taken just now' : 'Mark as taken',
          DoseMark.taken,
          isMain: true,
        ),
        if (late)
          option(
            'Taken at ${clockTime(context, slot!)}',
            DoseMark.taken,
            takenAt: slot,
          ),
        option('Mark as skipped', DoseMark.skipped),
      ];
    }
    return [
      if (slot == null && record.taken)
        option(
          'Mark another dose as taken',
          DoseMark.taken,
          isMain: true,
          another: true,
        ),
      if (record.taken)
        option('Change to skipped', DoseMark.skipped)
      else
        option('Change to taken just now', DoseMark.taken, isMain: true),
      option('Mark as not recorded', DoseMark.open),
    ];
  }
}
