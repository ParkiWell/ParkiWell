import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';

/// What a person said about a dose.
enum DoseMark {
  taken('taken'),
  skipped('skipped'),

  /// Clears an earlier answer. The backend stores an open dose with this
  /// status.
  open('scheduled');

  const DoseMark(this.status);

  final String status;
}

/// The last answer, kept so that it can be undone.
class DoseReceipt {
  final List<PlannedDose> doses;
  final DoseMark mark;

  /// When the answer was given.
  final DateTime at;

  /// The time the doses were taken. Null for a skip.
  final DateTime? takenAt;

  const DoseReceipt({
    required this.doses,
    required this.mark,
    required this.at,
    this.takenAt,
  });

  static const Duration lifetime = Duration(minutes: 3);

  String get names =>
      doses.length == 1 ? doses.single.name : '${doses.length} medications';

  /// "Levodopa marked as taken".
  String get message =>
      '$names marked as ${mark == DoseMark.taken ? 'taken' : 'skipped'}';
}

/// Records answers about doses, one at a time for each dose.
///
/// A second tap on a dose that is still being saved is ignored, so a tremor
/// double tap makes one record.
class DoseRecorder extends ChangeNotifier {
  final Singleton _store = Singleton();
  final Set<String> _saving = {};
  DoseReceipt? _receipt;
  bool _disposed = false;

  DoseReceipt? get receipt => _receipt;

  /// True while answers are being saved. A listener that shows doses waits
  /// for the end, so doses taken together leave the screen together.
  bool get isSaving => _saving.isNotEmpty;

  /// Saves [mark] for [doses]. Returns false when nothing was saved.
  Future<bool> record(
    List<PlannedDose> doses,
    DoseMark mark, {
    required DateTime now,
    DateTime? takenAt,
  }) async {
    final accepted = [
      for (final dose in doses)
        if (dose.canChange && _saving.add(dose.key)) dose,
    ];
    if (accepted.isEmpty) return false;
    notifyListeners();

    final time = takenAt ?? now;
    final saved = <PlannedDose>[];
    try {
      for (final dose in accepted) {
        // An answer always names the dose it belongs to. Without a set time
        // the moment of the answer identifies it.
        final slot = dose.record?.scheduledAt ?? dose.slot ?? time;
        final ok = await _store.recordMedicationTakenById(
          dose.scheduleId,
          scheduledAt: slot,
          takenAt: time,
          status: mark.status,
        );
        if (!ok) continue;
        saved.add(
          PlannedDose(
            scheduleId: dose.scheduleId,
            name: dose.name,
            details: dose.details,
            slot: dose.slot,
            record: DoseRecord(
              taken: mark == DoseMark.taken,
              scheduledAt: slot,
              takenAt: mark == DoseMark.taken ? time : null,
            ),
          ),
        );
      }
    } finally {
      _saving.removeAll(accepted.map((dose) => dose.key));
      if (saved.isNotEmpty) {
        _receipt = mark == DoseMark.open
            ? null
            : DoseReceipt(
                doses: saved,
                mark: mark,
                at: now,
                takenAt: mark == DoseMark.taken ? time : null,
              );
      }
      if (!_disposed) notifyListeners();
    }
    return saved.length == accepted.length;
  }

  /// Opens the doses of the last answer again.
  Future<bool> undo({required DateTime now}) {
    final last = _receipt;
    if (last == null) return Future.value(false);
    return record(last.doses, DoseMark.open, now: now);
  }

  /// Drops the receipt once it is older than [DoseReceipt.lifetime].
  void expire(DateTime now) {
    final last = _receipt;
    if (last == null || now.difference(last.at) < DoseReceipt.lifetime) return;
    _receipt = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

const String doseNotSaved = "Couldn't record the dose. Try again.";

/// The store keeps two doses of one medication without set times at least ten
/// minutes apart, so a repeated tap cannot add a second dose.
const String doseAlreadyRecorded =
    "This dose wasn't recorded because another dose of this medication was "
    'recorded in the last 10 minutes.';

/// Says that an answer could not be saved.
void showDoseNotSaved(BuildContext context, {bool another = false}) {
  HapticUtils.error();
  showAppMessage(context, another ? doseAlreadyRecorded : doseNotSaved);
}
