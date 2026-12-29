import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/modern_button.dart';
import 'dose_recorder.dart';
import 'home_clock.dart';

/// What the person chose in the dose sheet.
class DoseAnswer {
  final DoseMark mark;

  /// When the dose was taken. Null means now.
  final DateTime? takenAt;

  /// True for one more dose of a medication without set times.
  final bool another;

  const DoseAnswer(this.mark, {this.takenAt, this.another = false});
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

class _DoseSheet extends StatelessWidget {
  final List<PlannedDose> doses;
  final DateTime now;
  final VoidCallback onOpenMedications;

  const _DoseSheet({
    required this.doses,
    required this.now,
    required this.onOpenMedications,
  });

  PlannedDose get _dose => doses.first;

  String _state(BuildContext context) {
    final slot = _dose.slot;
    final time = slot == null ? null : clockTime(context, slot);
    final record = _dose.record;
    if (record == null) {
      if (time == null) return 'Any time today';
      return _dose.phaseAt(now) == DosePhase.overdue
          ? 'Was due at $time'
          : 'Due at $time';
    }
    final due = time == null ? '' : 'Due at $time. ';
    if (!record.taken) return '${due}Skipped.';
    final takenAt = record.takenAt;
    return takenAt == null
        ? '${due}Taken.'
        : '${due}Taken at ${clockTime(context, takenAt)}.';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    void answer(DoseAnswer value) => Navigator.pop(context, value);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.gutter,
          4,
          AppSpace.gutter,
          20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                doses.map((dose) => dose.name).join(', '),
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.6),
                style: textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: 8),
            Text(_state(context), style: textTheme.bodyLarge),
            if (doses.length == 1 && _dose.details.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(_dose.details, style: textTheme.bodyMedium),
            ],
            const SizedBox(height: 28),
            if (_dose.canChange) ..._answers(context, answer),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(64, 52)),
              onPressed: () {
                Navigator.pop(context);
                onOpenMedications();
              },
              child: const Text('See all medications'),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _answers(BuildContext context, ValueChanged<DoseAnswer> answer) {
    final record = _dose.record;
    final slot = _dose.slot;

    final List<Widget> buttons;
    if (record == null) {
      final late = _dose.phaseAt(now) == DosePhase.overdue;
      buttons = [
        ModernButton(
          text: late ? 'Taken just now' : 'Mark as taken',
          onPressed: () => answer(const DoseAnswer(DoseMark.taken)),
        ),
        if (late)
          ModernButton(
            text: 'Taken on time, at ${clockTime(context, slot!)}',
            isOutlined: true,
            onPressed: () => answer(DoseAnswer(DoseMark.taken, takenAt: slot)),
          ),
        ModernButton(
          text: 'Skipped',
          isOutlined: true,
          onPressed: () => answer(const DoseAnswer(DoseMark.skipped)),
        ),
      ];
    } else {
      buttons = [
        if (slot == null && record.taken)
          ModernButton(
            text: 'Record another dose now',
            onPressed: () =>
                answer(const DoseAnswer(DoseMark.taken, another: true)),
          ),
        if (record.taken)
          ModernButton(
            text: 'Change to skipped',
            isOutlined: true,
            onPressed: () => answer(const DoseAnswer(DoseMark.skipped)),
          )
        else
          ModernButton(
            text: 'Change to taken now',
            onPressed: () => answer(const DoseAnswer(DoseMark.taken)),
          ),
        ModernButton(
          text: 'Not taken yet',
          isOutlined: true,
          onPressed: () => answer(const DoseAnswer(DoseMark.open)),
        ),
      ];
    }
    return [
      for (final button in buttons) ...[button, const SizedBox(height: 14)],
    ];
  }
}
