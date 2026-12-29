import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';
import 'recovery_data.dart';
import 'week_ribbons.dart';

typedef GoalSave = void Function(int speech, int movement);

/// Opens the weekly goal editor.
Future<void> showGoalEditorSheet(
  BuildContext context, {
  required int speechGoal,
  required int movementGoal,
  required GoalSave onSave,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _GoalEditorSheet(
    speechGoal: speechGoal,
    movementGoal: movementGoal,
    onSave: onSave,
  ),
);

class _GoalEditorSheet extends StatefulWidget {
  final int speechGoal;
  final int movementGoal;
  final GoalSave onSave;

  const _GoalEditorSheet({
    required this.speechGoal,
    required this.movementGoal,
    required this.onSave,
  });

  @override
  State<_GoalEditorSheet> createState() => _GoalEditorSheetState();
}

class _GoalEditorSheetState extends State<_GoalEditorSheet> {
  late int _speech = widget.speechGoal;
  late int _movement = widget.movementGoal;

  @override
  Widget build(BuildContext context) {
    final total = _speech + _movement;
    return SheetFrame(
      title: 'Weekly goal',
      description: 'Pick a pace that feels comfortable.',
      action: ModernButton(
        text: total == 0 ? 'Save with no goal' : 'Save $total-session goal',
        onPressed: () {
          widget.onSave(_speech, _movement);
          Navigator.pop(context);
        },
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _GoalStepper(
              kind: PracticeKind.movement,
              value: _movement,
              onChanged: (value) => setState(() => _movement = value),
            ),
            const SizedBox(height: 28),
            _GoalStepper(
              kind: PracticeKind.speech,
              value: _speech,
              onChanged: (value) => setState(() => _speech = value),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalStepper extends StatelessWidget {
  static const int _maximum = 14;

  final PracticeKind kind;
  final int value;
  final ValueChanged<int> onChanged;

  const _GoalStepper({
    required this.kind,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    Widget step(IconData icon, String verb, int next) => IconButton.filledTonal(
      tooltip: '$verb ${kind.label} sessions goal',
      onPressed: next < 0 || next > _maximum
          ? null
          : () {
              HapticUtils.selectionClick();
              onChanged(next);
            },
      style: IconButton.styleFrom(
        minimumSize: const Size.square(AppSpace.control),
        backgroundColor: colors.surfaceVariant,
        foregroundColor: colors.textPrimary,
      ),
      icon: Icon(icon, size: 22),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(kind.label, style: textTheme.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                      value == 0
                          ? 'No goal'
                          : value == 1
                          ? 'Once a week'
                          : '$value times a week',
                      style: textTheme.bodyLarge?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            step(AppIcons.remove, 'Fewer', value - 1),
            const SizedBox(width: 12),
            step(AppIcons.add, 'More', value + 1),
          ],
        ),
        const SizedBox(height: 14),
        GoalRibbon(
          done: value,
          goal: _maximum,
          color: kind.colorOf(colors),
          light: kind.sheenOf(colors),
          phase: kind == PracticeKind.speech ? 2.2 : 0,
        ),
      ],
    );
  }
}
