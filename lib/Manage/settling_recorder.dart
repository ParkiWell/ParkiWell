import 'dart:async';

import 'package:flutter/material.dart';

import '../home/dose_recorder.dart';
import '../home/dose_sheet.dart';
import '../services/today_plan.dart';
import '../utils/haptic_utils.dart';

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

/// Records [doses] and reports the result by touch, and in words when the
/// save failed.
Future<void> recordDoses(
  BuildContext context,
  SettlingRecorder recorder,
  List<PlannedDose> doses,
  DoseMark mark, {
  DateTime? takenAt,
  String failure = _notSaved,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await recorder.record(doses, mark, takenAt: takenAt);
  switch (saved) {
    case null:
      return;
    case true when mark == DoseMark.taken:
      HapticUtils.success();
    case true:
      HapticUtils.mediumImpact();
    case false:
      HapticUtils.error();
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(failure)));
  }
}

/// Asks what happened with [dose] and records the answer.
Future<void> askAboutDose(
  BuildContext context,
  SettlingRecorder recorder,
  PlannedDose dose, {
  required VoidCallback onOpenMedications,
}) async {
  if (!dose.canChange) return;
  final answer = await showDoseSheet(
    context,
    [dose],
    now: DateTime.now(),
    onOpenMedications: onOpenMedications,
  );
  if (answer == null || !context.mounted) return;
  await recordDoses(
    context,
    recorder,
    [
      if (answer.another)
        // One more dose is a new record, so it leaves the old one behind.
        PlannedDose(
          scheduleId: dose.scheduleId,
          name: dose.name,
          details: dose.details,
        )
      else
        dose,
    ],
    answer.mark,
    takenAt: answer.takenAt,
    failure: answer.another ? doseAlreadyRecorded : _notSaved,
  );
}

const String _notSaved = 'That dose was not saved. Try again.';

/// The store keeps two doses of one unscheduled medication at least ten
/// minutes apart.
const String doseAlreadyRecorded =
    'This dose was already recorded a few minutes ago.';
