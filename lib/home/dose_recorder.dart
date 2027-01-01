import 'dart:async';

import 'package:flutter/material.dart';

import '../services/dose_changes.dart';
import '../services/open_work.dart';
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

  /// The doses that the same answer left with the record they already had, see
  /// [DoseRecorder.keepOne]. The message of the answer does not name them, and an
  /// undo opens them again as well.
  final DoseReceipt? kept;

  const DoseReceipt({
    required this.doses,
    required this.mark,
    required this.at,
    required this.changes,
    this.takenAt,
    this.kept,
  });

  DoseReceipt withKept(DoseReceipt? kept) => DoseReceipt(
    doses: doses,
    mark: mark,
    at: at,
    changes: changes,
    takenAt: takenAt,
    kept: kept,
  );

  static const Duration lifetime = Duration(minutes: 3);

  /// Whether every record is still as this answer left it. An undo would keep a
  /// later change, so it could not take back what the message of the answer says.
  bool get canUndo =>
      changes.every(Singleton().isLatestDoseChange) && (kept?.canUndo ?? true);

  String get names => doseNames(doses);

  /// Says which dose was skipped: " for yesterday at 5:00 PM", or " for Monday,
  /// December 28" without a set time. The doses of one answer share their time.
  String _skippedDose(BuildContext context) {
    final PlannedDose(:day, :slot) = doses.first;
    if (day == null) return '';
    final name = switch (daysFrom(at, day)) {
      0 => 'today',
      -1 => 'yesterday',
      _ => dayLabel(day, at),
    };
    if (slot != null) return ' for $name at ${clockTime(context, slot)}';
    return DateUtils.isSameDay(day, at) ? '' : ' for $name';
  }

  /// "Levodopa marked as taken at 8:10 PM".
  String message(BuildContext context) {
    final time = takenAt;
    return switch (mark) {
      DoseMark.open => 'Dose record removed for $names',
      DoseMark.skipped => '$names marked as skipped${_skippedDose(context)}',
      DoseMark.taken when time == null => '$names marked as taken',
      DoseMark.taken =>
        '$names marked as taken at ${clockTime(context, time!)}'
            '${DateUtils.isSameDay(time, at) ? '' : ' on ${shortDate(time, at)}'}',
    };
  }
}

/// The part of an answer that waits for the person to say whether each dose is
/// one more dose. [DoseRecorder.confirm] records them.
class DoseQuestion {
  /// The answer, with the doses of it that were saved.
  final DoseReceipt answer;

  /// The doses that were not saved, with the one that is already recorded.
  final Map<PlannedDose, TakenNearby> takenNearby;

  const DoseQuestion(this.answer, this.takenNearby);
}

/// What became of one answer, dose by dose.
class DoseReport {
  /// Null when no dose was saved.
  final DoseReceipt? receipt;

  /// The doses that were not saved, by reason.
  final Map<DoseResult, List<PlannedDose>> refused;

  /// The doses that can be repeats of recorded ones. Null when there are none.
  final DoseQuestion? question;

  /// The answer that an undo was to take back. Null for a new answer.
  final DoseMark? undoing;

  const DoseReport({
    required this.receipt,
    required this.refused,
    this.question,
    this.undoing,
  });

  bool get isComplete => refused.isEmpty && question == null;

  /// Names every dose that was not saved, and says why.
  String get refusal => [
    for (final MapEntry(key: reason, value: doses) in refused.entries)
      _refusal(reason, doses),
    if (question case final question?)
      _refusal(DoseResult.needsConfirmation, [...question.takenNearby.keys]),
  ].join(' ');

  /// The whole outcome, for a screen that shows it in one message.
  String message(BuildContext context) {
    final saved = receipt?.message(context);
    if (saved == null) return refusal;
    return isComplete ? saved : '$saved. $refusal';
  }

  String _refusal(DoseResult reason, List<PlannedDose> doses) {
    final names = doseNames(doses);
    final one = doses.length == 1;
    final notAdded = one
        ? "so this one wasn't added"
        : "so these weren't added";
    final given = 'You already recorded ${one ? 'a dose' : 'doses'} of $names';
    return switch (reason) {
      DoseResult.alreadyRecorded =>
        one
            ? "This dose of $names already has a record, so it wasn't changed."
            : "$names already have records for these doses, so they weren't "
                  'changed.',
      DoseResult.recordedNearby =>
        '$given within 10 minutes of that time, $notAdded.',
      DoseResult.needsConfirmation => '$given near that time, $notAdded.',
      DoseResult.futureTime =>
        "$names ${one ? "wasn't" : "weren't"} recorded because that time "
            "hasn't come yet. Choose an earlier time.",
      DoseResult.gone =>
        one
            ? "The record for $names is no longer available, so it wasn't "
                  'changed.'
            : "The records for $names are no longer available, so they "
                  "weren't changed.",
      DoseResult.changedSince =>
        "Couldn't undo the change to $names, because "
            '${one ? 'the record has' : 'the records have'} been edited since '
            'then.',
      DoseResult.notSaved when undoing != null =>
        "Couldn't undo. ${_unchanged(undoing!, names, one: one)}",
      DoseResult.saved ||
      DoseResult.notSaved => "Couldn't save the change to $names. Try again.",
    };
  }

  /// What the records still say after an undo that failed.
  static String _unchanged(DoseMark mark, String names, {required bool one}) =>
      switch (mark) {
        DoseMark.taken =>
          '$names ${one ? 'is' : 'are'} still recorded as taken.',
        DoseMark.skipped =>
          '$names ${one ? 'is' : 'are'} still recorded as skipped.',
        DoseMark.open when one => "The dose record for $names hasn't changed.",
        DoseMark.open => "The dose records for $names haven't changed.",
      };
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

  static const Duration defaultSettle = OpenWork.settleTime;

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
    return _saveAll(
      doses,
      DoseReceipt(
        doses: const [],
        mark: mark,
        at: now,
        takenAt: mark == DoseMark.taken ? takenAt ?? now : null,
        changes: const [],
      ),
    );
  }

  /// Records the doses of [question], after the person said that each is one
  /// more dose. They join the receipt of the doses that were saved with the same
  /// answer, so Undo takes back all of it.
  Future<DoseReport> confirm(DoseQuestion question) => _saveAll(
    [...question.takenNearby.keys],
    question.answer,
    isConfirmed: true,
  );

  /// Notes that the doses of [question] are the ones that are already recorded,
  /// so that the app does not ask for them again. See `keepOneDose` of the store.
  ///
  /// The receipt takes the notes back. It is null when none was needed. When other
  /// doses were saved with the same answer, [receipt] takes back both. The second
  /// list has the doses that still have no record, because the recorded one
  /// belongs to another dose.
  Future<(DoseReceipt?, List<PlannedDose>)> keepOne(
    DoseQuestion question,
  ) async {
    final answer = question.answer;
    final kept = <PlannedDose>[];
    final changes = <DoseChange>[];
    final open = <PlannedDose>[];
    // The page moves on to the next dose, as after an answer.
    _settle();
    for (final dose in question.takenNearby.keys) {
      // Nobody planned one more dose, so nothing asks for it.
      if (!dose.isOpen || dose.day == null) continue;
      final outcome = await _store.keepOneDose(
        dose.scheduleId,
        slot: dose.slot,
        day: dose.day,
        now: answer.at,
        time: answer.takenAt ?? answer.at,
        savedTogether: {for (final change in answer.changes) change.eventId},
      );
      if (outcome?.change case final change?) {
        kept.add(dose);
        changes.add(change);
      } else {
        open.add(dose);
      }
    }
    if (kept.isEmpty) {
      _endSettling();
      return (null, open);
    }
    final notes = DoseReceipt(
      doses: kept,
      mark: DoseMark.open,
      at: answer.at,
      changes: changes,
    );
    if (answer.doses.isNotEmpty) {
      _receipt = answer.withKept(notes);
      if (!_disposed) notifyListeners();
    }
    return (notes, open);
  }

  /// Saves the mark of [answer] for [doses] and adds them to it.
  Future<DoseReport> _saveAll(
    List<PlannedDose> doses,
    DoseReceipt answer, {
    bool isConfirmed = false,
  }) async {
    // It starts before the save, because the store notifies its listeners first
    // and a screen reads isSettling when it hears from them.
    _settle();
    final accepted = [
      for (final dose in doses)
        if (_saving.add(dose.key)) dose,
    ];
    notifyListeners();

    final saved = <PlannedDose>[];
    final changes = <DoseChange>[];
    final refused = <DoseResult, List<PlannedDose>>{};
    final takenNearby = <PlannedDose, TakenNearby>{};
    DoseReceipt all() => DoseReceipt(
      doses: [...answer.doses, ...saved],
      mark: answer.mark,
      at: answer.at,
      takenAt: answer.takenAt,
      changes: [...answer.changes, ...changes],
    );
    final DoseReceipt result;
    try {
      for (final dose in accepted) {
        final outcome = await _write(dose, all(), isConfirmed: isConfirmed);
        if (outcome.change case final change?) {
          saved.add(dose);
          changes.add(change);
        } else if (outcome.takenNearby case final near?) {
          takenNearby[dose] = near;
        } else {
          refused.putIfAbsent(outcome.result, () => []).add(dose);
        }
      }
    } finally {
      _saving.removeAll(accepted.map((dose) => dose.key));
      result = all();
      if (saved.isNotEmpty) {
        _receipt = result;
      } else {
        // Nothing moved, so the person can answer again at once.
        _settling?.cancel();
        _settling = null;
      }
      if (!_disposed) notifyListeners();
    }
    return DoseReport(
      receipt: result.doses.isEmpty ? null : result,
      refused: refused,
      question: takenNearby.isEmpty ? null : DoseQuestion(result, takenNearby),
    );
  }

  /// Saves the mark of [answer] for [dose]. The doses that [answer] already has
  /// were taken together with it, so it repeats none of them.
  Future<DoseWrite> _write(
    PlannedDose dose,
    DoseReceipt answer, {
    required bool isConfirmed,
  }) async {
    final savedTogether = {for (final change in answer.changes) change.eventId};
    final record = dose.record;
    if (record == null) {
      return _store.recordDose(
        dose.scheduleId,
        slot: dose.slot,
        day: dose.day,
        mark: answer.mark,
        takenAt: answer.takenAt,
        now: answer.at,
        isConfirmed: isConfirmed,
        savedTogether: savedTogether,
      );
    }
    final id = record.id;
    if (id == null) {
      return (result: DoseResult.gone, change: null, takenNearby: null);
    }
    return _store.changeDose(
      id,
      mark: answer.mark,
      takenAt: answer.takenAt,
      now: answer.at,
      isConfirmed: isConfirmed,
      savedTogether: savedTogether,
    );
  }

  /// Puts the doses of [answer] back to what they were before it. Returns null
  /// while one of them is being saved.
  ///
  /// A message can offer to undo an answer that is not the last one any more. The
  /// answers after it stay as they are.
  Future<DoseReport?> undo(DoseReceipt answer) async {
    final keys = {for (final dose in answer.doses) dose.key};
    if (_saving.any(keys.contains)) return null;
    // A message can have a copy of the receipt, see [DoseReceipt.withKept].
    final isLast = identical(answer.changes, _receipt?.changes);
    if (isLast) {
      // Undo replies to the last answer, so it does not wait for its end.
      _settling?.cancel();
      _settling = null;
    }
    _saving.addAll(keys);
    notifyListeners();
    try {
      final (report, retry) = await undoDoses(answer);
      if (isLast) _receipt = retry;
      return report;
    } finally {
      _saving.removeAll(keys);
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
  if (receipt.kept case final kept?) {
    final (report, retry) = await undoDoses(receipt.withKept(null));
    final (notes, openNotes) = await undoDoses(kept);
    return (
      DoseReport(
        receipt: null,
        refused: joinRefused(report.refused, notes.refused),
        undoing: receipt.mark,
      ),
      retry?.withKept(openNotes) ?? openNotes,
    );
  }
  final refused = <DoseResult, List<PlannedDose>>{};
  final retryDoses = <PlannedDose>[];
  final retryChanges = <DoseChange>[];
  for (final (index, change) in receipt.changes.indexed) {
    final dose = receipt.doses[index];
    final (:result, change: _, takenNearby: _) = await Singleton().undoDose(
      change,
    );
    if (result == DoseResult.saved) continue;
    refused.putIfAbsent(result, () => []).add(dose);
    if (result == DoseResult.notSaved) {
      retryDoses.add(dose);
      retryChanges.add(change);
    }
  }
  return (
    DoseReport(receipt: null, refused: refused, undoing: receipt.mark),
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

/// The doses of two answers that were not saved, by reason.
Map<DoseResult, List<PlannedDose>> joinRefused(
  Map<DoseResult, List<PlannedDose>> first,
  Map<DoseResult, List<PlannedDose>> second,
) => {
  for (final reason in {...first.keys, ...second.keys})
    reason: [...?first[reason], ...?second[reason]],
};

/// Shows [message] with an "Undo" for [receipt] and for no other answer. Without
/// [onUndo] it works after the screen of the answer has closed.
void showUndoMessage(
  ScaffoldMessengerState messenger,
  String message,
  DoseReceipt receipt, {
  VoidCallback? onUndo,
}) => showAppMessageOn(
  messenger,
  message,
  onUndo: onUndo ?? () => undoFromMessage(messenger, receipt),
  records: Singleton(),
  canUndo: () => receipt.canUndo,
);

/// Undoes [receipt] from a message, which can outlive the screen of the answer.
/// It says so when the records stay as they are.
Future<void> undoFromMessage(
  ScaffoldMessengerState messenger,
  DoseReceipt receipt,
) async {
  final (report, _) = await undoDoses(receipt);
  if (report.isComplete) {
    HapticUtils.mediumImpact();
    return;
  }
  HapticUtils.error();
  if (messenger.mounted) showAppMessageOn(messenger, report.refusal);
}

/// Says which doses were not saved, and why.
void showDoseRefusal(BuildContext context, DoseReport report) {
  HapticUtils.error();
  showAppMessage(context, report.refusal);
}
