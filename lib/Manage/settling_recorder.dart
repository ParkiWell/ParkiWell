import 'dart:async';

import 'package:flutter/material.dart';

import '../home/dose_recorder.dart';
import '../home/dose_sheet.dart';
import '../services/today_plan.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';

/// Records doses for one screen and ignores taps that follow too closely.
///
/// A recorded dose brings the next one to the same place on the screen. A
/// tremor can turn one tap into two, so no other dose is accepted until
/// [settle] has passed.
class SettlingRecorder extends ChangeNotifier {
  static const Duration settle = Duration(milliseconds: 1200);

  final DoseRecorder _recorder = DoseRecorder();
  Timer? _settling;
  bool _disposed = false;

  bool get isSettling => _settling != null || _recorder.isSaving;

  /// Saves [mark] for [doses]. Returns null when the tap was ignored.
  Future<DoseReport?> record(
    List<PlannedDose> doses,
    DoseMark mark, {
    DateTime? takenAt,
  }) async {
    if (isSettling) return null;
    // Set before the save, because the store notifies its listeners first
    // and a screen reads isSettling when it hears from them.
    _settling = Timer(settle, () {
      _settling = null;
      if (!_disposed) notifyListeners();
    });
    return _recorder.save(doses, mark, now: DateTime.now(), takenAt: takenAt);
  }

  @override
  void dispose() {
    _disposed = true;
    _settling?.cancel();
    _recorder.dispose();
    super.dispose();
  }
}

/// Records [doses], says what was saved and what was not, and offers to undo
/// the saved part.
Future<void> recordDoses(
  BuildContext context,
  SettlingRecorder recorder,
  List<PlannedDose> doses,
  DoseMark mark, {
  DateTime? takenAt,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final report = await recorder.record(doses, mark, takenAt: takenAt);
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
  SettlingRecorder recorder,
  List<PlannedDose> doses, {
  VoidCallback? onOpenMedications,
}) async {
  if (!doses.first.canChange) return;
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
