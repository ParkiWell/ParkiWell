import 'package:flutter/material.dart';

import '../home/dose_question.dart';
import '../home/dose_recorder.dart';
import '../home/dose_sheet.dart';
import '../services/today_plan.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';

/// Records [doses], says what was saved and what was not, and offers to undo
/// the saved part.
Future<void> recordDoses(
  BuildContext context,
  DoseRecorder recorder,
  List<PlannedDose> doses,
  DoseMark mark, {
  DateTime? takenAt,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final report = await saveDoses(
    context,
    recorder,
    doses,
    mark,
    now: DateTime.now(),
    takenAt: takenAt,
  );
  if (report == null || !messenger.mounted) return;
  if (!report.isComplete) {
    HapticUtils.error();
  } else if (mark == DoseMark.taken) {
    HapticUtils.success();
  } else {
    HapticUtils.mediumImpact();
  }
  _show(messenger, report);
}

void _show(ScaffoldMessengerState messenger, DoseReport report) {
  final receipt = report.receipt;
  showAppMessageOn(
    messenger,
    report.message(messenger.context),
    onUndo: receipt == null ? null : () => _undo(messenger, receipt),
  );
}

Future<void> _undo(
  ScaffoldMessengerState messenger,
  DoseReceipt receipt,
) async {
  final (report, _) = await undoDoses(receipt);
  if (report.isComplete) {
    HapticUtils.mediumImpact();
  } else {
    HapticUtils.error();
    if (messenger.mounted) showAppMessageOn(messenger, report.refusal);
  }
}

/// Asks what happened with [doses], which share one time, and records the
/// answer.
Future<void> askAboutDoses(
  BuildContext context,
  DoseRecorder recorder,
  List<PlannedDose> doses, {
  VoidCallback? onOpenMedications,
}) async {
  if (recorder.isSettling) return;
  final answer = await showDoseSheet(
    context,
    doses,
    now: DateTime.now(),
    onOpenMedications: onOpenMedications,
  );
  if (answer == null || !context.mounted) return;
  await recordDoses(
    context,
    recorder,
    answer.doses,
    answer.mark,
    takenAt: answer.takenAt,
  );
}
