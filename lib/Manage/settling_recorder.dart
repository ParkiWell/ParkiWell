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

  /// The last answer that was saved.
  DoseReceipt? get receipt => _recorder.receipt;

  /// Saves [mark] for [doses]. Returns null when the tap was ignored and
  /// false when a dose could not be saved.
  Future<bool?> record(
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
    return _recorder.record(doses, mark, now: DateTime.now(), takenAt: takenAt);
  }

  @override
  void dispose() {
    _disposed = true;
    _settling?.cancel();
    _recorder.dispose();
    super.dispose();
  }
}

/// Records [doses], confirms the result, and offers to undo a first answer.
Future<void> recordDoses(
  BuildContext context,
  SettlingRecorder recorder,
  List<PlannedDose> doses,
  DoseMark mark, {
  DateTime? takenAt,
  String failure = doseNotSaved,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  // Undo opens a dose again. For a corrected answer that would be a third
  // state and not the one before, so a correction is changed in the sheet.
  final canUndo = mark != DoseMark.open && doses.every((dose) => dose.isOpen);
  final saved = await recorder.record(doses, mark, takenAt: takenAt);
  if (saved == null) return;
  if (!saved) {
    HapticUtils.error();
    showAppMessageOn(messenger, failure);
    return;
  }
  mark == DoseMark.taken ? HapticUtils.success() : HapticUtils.mediumImpact();
  final receipt = recorder.receipt;
  if (receipt == null || !canUndo) return;
  showAppMessageOn(
    messenger,
    receipt.message,
    onUndo: () => _undo(messenger, receipt),
  );
}

/// The screen of the first answer may be closed by now, so this uses a recorder
/// of its own.
Future<void> _undo(
  ScaffoldMessengerState messenger,
  DoseReceipt receipt,
) async {
  final recorder = DoseRecorder();
  final saved = await recorder.record(
    receipt.doses,
    DoseMark.open,
    now: DateTime.now(),
  );
  recorder.dispose();
  if (saved) {
    HapticUtils.mediumImpact();
  } else {
    HapticUtils.error();
    showAppMessageOn(messenger, "Couldn't undo the change. Try again.");
  }
}

/// Asks what happened with [doses], which share one time, and records the
/// answer.
Future<void> askAboutDoses(
  BuildContext context,
  SettlingRecorder recorder,
  List<PlannedDose> doses, {
  required VoidCallback onOpenMedications,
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
    answer.toRecord,
    answer.mark,
    takenAt: answer.takenAt,
    failure: answer.another ? doseAlreadyRecorded : doseNotSaved,
  );
}
