import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../Manage/choice_tile.dart' show FieldError;
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';
import '../widgets/weekly_goal.dart';

/// Stores the goals. Returns false when the device did not store them.
typedef GoalSave = Future<bool> Function(int speech, int movement);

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

  bool _isSaving = false;
  bool _hasFailed = false;

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _hasFailed = false;
    });
    final isSaved = await widget.onSave(_speech, _movement);
    if (!mounted) return;
    if (isSaved) {
      HapticUtils.success();
      Navigator.pop(context);
      return;
    }
    HapticUtils.error();
    setState(() {
      _isSaving = false;
      _hasFailed = true;
    });
  }

  /// A restored backup can hold a goal above the usual maximum. The stepper
  /// needs room for it, or neither of its buttons would work.
  static int _maximumFor(int saved) => math.max(14, saved);

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: 'Weekly goals',
      action: ModernButton(
        text: 'Save goals',
        isLoading: _isSaving,
        onPressed: _save,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Scrolls with the steppers, which large text would push off the
            // sheet.
            Text(
              "Choose how many sessions you'd like to complete each week. "
              'Motion Coach sessions count as movement. For no goal, choose '
              'zero.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpace.s6),
            WeeklyGoalStepper(
              label: 'Movement sessions',
              value: _movement,
              maximum: _maximumFor(widget.movementGoal),
              onChanged: (value) => setState(() => _movement = value),
            ),
            const SizedBox(height: AppSpace.s6),
            WeeklyGoalStepper(
              label: 'Speech sessions',
              value: _speech,
              maximum: _maximumFor(widget.speechGoal),
              onChanged: (value) => setState(() => _speech = value),
            ),
            if (_hasFailed)
              const FieldError("Couldn't save your goals. Try again."),
          ],
        ),
      ),
    );
  }
}
