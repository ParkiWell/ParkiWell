import 'dart:async';

import 'package:flutter/material.dart';

import '../services/dose_changes.dart';
import '../services/today_plan.dart';
import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../widgets/app_feedback.dart';
import 'dose_words.dart';

export '../services/dose_changes.dart' show DoseMark, DoseResult;

/// The last answer, kept so that it can be undone.
class DoseReceipt {
  /// The doses that were saved, with their new record.
  final List<PlannedDose> doses;
  final DoseMark mark;

  /// When the answer was given.
  final DateTime at;

  /// The time the doses were taken. Null unless they were marked as taken.
  final DateTime? takenAt;

  /// What each dose needs to go back to its state before the answer.
  final List<DoseChange> changes;

  const DoseReceipt({
    required this.doses,
    required this.mark,
    required this.at,
    required this.changes,
    this.takenAt,
  });

  static const Duration lifetime = Duration(minutes: 3);

  String get names => doseNames(doses);

  /// "Levodopa marked as taken at 8:10 PM".
  String message(BuildContext context) {
    final time = takenAt;
    return switch (mark) {
      DoseMark.open => 'Dose record cleared for $names',
      DoseMark.skipped => '$names marked as skipped',
      DoseMark.taken when time == null => '$names marked as taken',
      DoseMark.taken =>
        '$names marked as taken at ${clockTime(context, time!)}'
            '${DateUtils.isSameDay(time, at) ? '' : ' on ${shortDate(time, at)}'}',
    };
  }
}

/// What became of one answer, dose by dose.
class DoseReport {
  /// Null when no dose was saved.
  final DoseReceipt? receipt;

  /// The doses that were not saved, by reason.
  final Map<DoseResult, List<PlannedDose>> refused;

  const DoseReport({required this.receipt, required this.refused});

  bool get isComplete => refused.isEmpty;

  /// Names every dose that was not saved, and says why.
  String get refusal => [
    for (final MapEntry(key: reason, value: doses) in refused.entries)
      _refusal(reason, doses),
  ].join(' ');

  /// The whole outcome, for a screen that shows it in one message.
  String message(BuildContext context) {
    final saved = receipt?.message(context);
    if (saved == null) return refusal;
    return isComplete ? saved : '$saved. $refusal';
  }

  static String _refusal(DoseResult reason, List<PlannedDose> doses) {
    final names = doseNames(doses);
    final one = doses.length == 1;
    final was = one ? "wasn't" : "weren't";
    return switch (reason) {
      DoseResult.alreadyRecorded =>
        "$names $was changed because ${one ? 'this dose' : 'these doses'} "
            'already ${one ? 'has a record' : 'have records'}.',
      DoseResult.recordedNearby =>
        "$names $was recorded because another dose of "
            '${one ? 'this medication' : 'these medications'} is recorded '
            'within 10 minutes of that time.',
      DoseResult.futureTime =>
        "$names $was recorded because the selected time is in the future.",
      DoseResult.gone =>
        "$names $was changed because the "
            '${one ? 'record is' : 'records are'} no longer available.',
      DoseResult.changedSince =>
        "The change to $names $was undone because "
            '${one ? 'the record was' : 'the records were'} edited later.',
      DoseResult.saved ||
      DoseResult.notSaved => "Couldn't save the change to $names. Try again.",
    };
  }
}

/// Records answers about doses for one screen, and ignores taps that follow
/// too closely.
///
/// A recorded dose moves the page, and the button of another medication can
/// arrive under the finger. A tremor can turn one tap into two, so no other
/// answer is accepted until [settle] has passed.
class DoseRecorder extends ChangeNotifier {
  DoseRecorder({this.settle = defaultSettle}) {
    _store.addListener(_dropOldReceipt);
  }

  static const Duration defaultSettle = Duration(milliseconds: 1200);

  /// How long the next answer is ignored after one was given.
  final Duration settle;
  Timer? _settling;

  final Singleton _store = Singleton();
  final Set<String> _saving = {};
  DoseReceipt? _receipt;
  bool _disposed = false;

  DoseReceipt? get receipt => _receipt;

  /// True while answers are being saved. A listener that shows doses waits
  /// for the end, so doses taken together leave the screen together.
  bool get isSaving => _saving.isNotEmpty;

  /// True while a tap can still belong to the last answer. No dose is saved
  /// then, and a screen opens no recording options.
  bool get isSettling => _settling != null || isSaving;

  void _settle() {
    _settling?.cancel();
    _settling = settle > Duration.zero ? Timer(settle, _endSettling) : null;
  }

  void _endSettling() {
    _settling?.cancel();
    _settling = null;
    if (!_disposed) notifyListeners();
  }

  /// Saves [mark] for [doses]. A dose with a record is changed, and one without
  /// is recorded. Returns null when the answer was ignored, see [isSettling].
  Future<DoseReport?> save(
    List<PlannedDose> doses,
    DoseMark mark, {
    required DateTime now,
    DateTime? takenAt,
  }) async {
    if (isSettling) return null;
    // It starts before the save, because the store notifies its listeners first
    // and a screen reads isSettling when it hears from them.
    _settle();
    final accepted = [
      for (final dose in doses)
        if (_saving.add(dose.key)) dose,
    ];
    notifyListeners();

    final time = takenAt ?? now;
    final saved = <PlannedDose>[];
    final changes = <DoseChange>[];
    final refused = <DoseResult, List<PlannedDose>>{};
    try {
      for (final dose in accepted) {
        final (:result, :change) = await _write(dose, mark, now, time);
        if (change == null) {
          refused.putIfAbsent(result, () => []).add(dose);
        } else {
          saved.add(dose);
          changes.add(change);
        }
      }
    } finally {
      _saving.removeAll(accepted.map((dose) => dose.key));
      if (saved.isNotEmpty) {
        _receipt = DoseReceipt(
          doses: saved,
          mark: mark,
          at: now,
          takenAt: mark == DoseMark.taken ? time : null,
          changes: changes,
        );
      } else {
        // Nothing moved, so the person can answer again at once.
        _settling?.cancel();
        _settling = null;
      }
      if (!_disposed) notifyListeners();
    }
    return DoseReport(
      receipt: saved.isEmpty ? null : _receipt,
      refused: refused,
    );
  }

  Future<DoseWrite> _write(
    PlannedDose dose,
    DoseMark mark,
    DateTime now,
    DateTime time,
  ) async {
    final record = dose.record;
    if (record == null) {
      return _store.recordDose(
        dose.scheduleId,
        slot: dose.slot,
        mark: mark,
        takenAt: time,
        now: now,
      );
    }
    final id = record.id;
    if (id == null || !dose.canChange) {
      return (result: DoseResult.gone, change: null);
    }
    return _store.changeDose(id, mark: mark, takenAt: time, now: now);
  }

  /// Puts the doses of the last answer back to what they were before it.
  /// Returns null when there is nothing to undo.
  Future<DoseReport?> undoLast() async {
    final last = _receipt;
    if (last == null || isSaving) return null;
    // Undo is an answer to the last one, so it does not wait for the end of it.
    _settling?.cancel();
    _settling = null;
    _saving.addAll(last.doses.map((dose) => dose.key));
    notifyListeners();
    try {
      final (report, retry) = await undoDoses(last);
      _receipt = retry;
      return report;
    } finally {
      _saving.clear();
      if (!_disposed) notifyListeners();
    }
  }

  /// Drops the receipt once it is older than [DoseReceipt.lifetime].
  void expire(DateTime now) {
    final last = _receipt;
    if (last == null || now.difference(last.at) < DoseReceipt.lifetime) return;
    _receipt = null;
    notifyListeners();
  }

  /// A receipt is out of date once all its doses were changed elsewhere.
  void _dropOldReceipt() {
    final last = _receipt;
    if (last == null || isSaving) return;
    if (last.changes.any(_store.isLatestDoseChange)) return;
    _receipt = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _settling?.cancel();
    _store.removeListener(_dropOldReceipt);
    super.dispose();
  }
}

/// Undoes [receipt]. It needs no recorder, because the screen of the answer may
/// be closed by now. The second value is a receipt for the doses that could
/// not be saved and can be tried again.
Future<(DoseReport, DoseReceipt?)> undoDoses(DoseReceipt receipt) async {
  final refused = <DoseResult, List<PlannedDose>>{};
  final retryDoses = <PlannedDose>[];
  final retryChanges = <DoseChange>[];
  for (final (index, change) in receipt.changes.indexed) {
    final dose = receipt.doses[index];
    final (:result, change: _) = await Singleton().undoDose(change);
    if (result == DoseResult.saved) continue;
    refused.putIfAbsent(result, () => []).add(dose);
    if (result == DoseResult.notSaved) {
      retryDoses.add(dose);
      retryChanges.add(change);
    }
  }
  return (
    DoseReport(receipt: null, refused: refused),
    retryDoses.isEmpty
        ? null
        : DoseReceipt(
            doses: retryDoses,
            mark: receipt.mark,
            at: receipt.at,
            takenAt: receipt.takenAt,
            changes: retryChanges,
          ),
  );
}

/// Says which doses were not saved, and why.
void showDoseRefusal(BuildContext context, DoseReport report) {
  HapticUtils.error();
  showAppMessage(context, report.refusal);
}
