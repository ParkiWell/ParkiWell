import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/dose_changes.dart' show keepsItsDay;
import '../services/medication_schedule.dart' show MedicationSchedule;
import '../services/record_rows.dart' show MedicationRow;
import '../services/today_plan.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/modern_button.dart';
import '../widgets/settle_touches.dart';
import '../widgets/sheet_frame.dart';
import '../widgets/time_wheel.dart' show roundedTime;
import '../widgets/when_field.dart' show MomentPicker;
import 'dose_recorder.dart';
import 'dose_words.dart';

/// What the person chose in the dose sheet.
class DoseAnswer {
  /// The doses the answer is about. A dose without a record is recorded, and
  /// one with a record is changed.
  final List<PlannedDose> doses;
  final DoseMark mark;

  /// When the dose was taken. Null means now.
  final DateTime? takenAt;

  const DoseAnswer(this.doses, this.mark, {this.takenAt});
}

/// Asks what happened with [doses], which share one time and one state.
/// Returns null when the sheet closes without an answer.
Future<DoseAnswer?> showDoseSheet(
  BuildContext context,
  List<PlannedDose> doses, {
  required DateTime now,
  VoidCallback? onOpenMedications,
}) {
  HapticUtils.lightImpact();
  return showAppSheet<DoseAnswer>(
    context: context,
    builder: (_) => _DoseSheet(
      doses: doses,
      now: now,
      onOpenMedications: onOpenMedications,
    ),
  );
}

/// Stands above the button when an answer does not belong to a scheduled dose.
const String addsSeparateRecord =
    'This adds a separate record for a dose you have already taken.';

/// "Mark as taken", with the number of doses when there are several.
String markAsTakenLabel(int selected, int all) => switch (selected) {
  1 => 'Mark as taken',
  2 when all == 2 => 'Mark both as taken',
  _ when selected == all => 'Mark all $all as taken',
  _ => 'Mark $selected as taken',
};

class _DoseSheet extends StatefulWidget {
  final List<PlannedDose> doses;
  final DateTime now;
  final VoidCallback? onOpenMedications;

  const _DoseSheet({
    required this.doses,
    required this.now,
    required this.onOpenMedications,
  });

  @override
  State<_DoseSheet> createState() => _DoseSheetState();
}

class _DoseSheetState extends State<_DoseSheet> {
  /// The doses to answer for. It starts with the whole group, and the person
  /// can leave some of them out.
  late final Set<PlannedDose> _selected = {...widget.doses};

  /// The time on display while the person sets one. Null shows the answers.
  DateTime? _time;

  /// True while the time belongs to one more dose, and not to this one.
  bool _addsAnother = false;

  PlannedDose get _dose => widget.doses.first;
  bool get _isGroup => widget.doses.length > 1;

  /// Whether "just now" can still be meant for this dose. Only one with a set
  /// time can reach into the next day.
  bool get _isRecent {
    final day = _dose.day;
    final slot = _dose.slot;
    return day == null ||
        DateUtils.isSameDay(day, widget.now) ||
        (slot != null && widget.now.difference(slot) <= TodayPlan.carryOver);
  }

  void _answer(DoseMark mark, {DateTime? takenAt}) {
    // Without a set time, a dose that was taken on another day is not the one of
    // this day, which stays open.
    final isOfAnotherDay =
        takenAt != null &&
        _dose.isOpen &&
        _dose.slot == null &&
        !DateUtils.isSameDay(takenAt, _dose.day);
    // The order of the group is the order on screen.
    final doses = [
      for (final dose in widget.doses)
        if (_selected.contains(dose)) dose,
    ];
    Navigator.pop(
      context,
      DoseAnswer(
        !_addsAnother && !isOfAnotherDay
            ? doses
            : [
                PlannedDose(
                  scheduleId: _dose.scheduleId,
                  name: _dose.name,
                  details: _dose.details,
                ),
              ],
        mark,
        takenAt: takenAt,
      ),
    );
  }

  void _chooseTime({bool another = false}) {
    final now = widget.now;
    final day = _dose.day ?? now;
    // Without a known time, the form starts at the present time on the day of the
    // dose.
    final known =
        (another ? null : _dose.record?.takenAt ?? _dose.slot) ??
        roundedTime(
          DateTime(day.year, day.month, day.day, now.hour, now.minute),
        );
    setState(() {
      _addsAnother = another;
      _time = known.isAfter(now) ? now : known;
    });
  }

  void _saveTime(DateTime time) {
    if (!MomentPicker.isValid(time)) {
      // The line above the wheel says why.
      HapticUtils.error();
      return;
    }
    if (!_addsAnother && _dose.record?.takenAt == time) {
      Navigator.pop(context);
      return;
    }
    _answer(DoseMark.taken, takenAt: time);
  }

  List<String> _facts(BuildContext context) {
    final record = _dose.record;
    final slot = _dose.slot;
    final now = widget.now;
    return [
      if (slot != null || record == null)
        doseTiming(context, slot, now, day: _dose.day)
      else if (!DateUtils.isSameDay(record.scheduledAt, now))
        shortDayLabel(record.scheduledAt, now),
      if (_dose.phaseAt(now) != DosePhase.due) doseStatus(context, _dose, now),
    ];
  }

  /// Names a dose that is still to come. Someone who took the dose of noon late
  /// could otherwise record it as the one of tonight.
  String _aheadOfTime(BuildContext context) {
    final time = clockTime(context, _dose.slot!);
    final away = countdownText(_dose.slot!, widget.now);
    return _isGroup
        ? "These are your $time doses. They're scheduled $away."
        : "This is your $time dose. It's scheduled $away.";
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final time = _time;
    final openMedications = widget.onOpenMedications;
    final large = usesLargeText(context);

    // The form for the time takes the place of the answers.
    return SettleTouches(
      trigger: time == null,
      child: SheetFrame(
        title: _isGroup ? '${widget.doses.length} medications' : _dose.name,
        // The strength tells two medications with one name apart.
        detail: _isGroup || _dose.details.isEmpty ? null : _dose.details,
        // The form for the time has a "Back" button.
        showsClose: time == null || _selected.isEmpty,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_dose.phaseAt(widget.now) == DosePhase.later)
                Text(_aheadOfTime(context), style: textTheme.bodyLarge)
              else
                MetadataLine(_facts(context), style: textTheme.bodyLarge),
              if (_isGroup) ...[
                const SizedBox(height: AppSpace.s3),
                for (final dose in widget.doses)
                  _DoseCheck(
                    dose: dose,
                    isSelected: _selected.contains(dose),
                    onChanged: (selected) => setState(
                      () => selected
                          ? _selected.add(dose)
                          : _selected.remove(dose),
                    ),
                  ),
              ],
              SizedBox(height: large ? AppSpace.s3 : AppSpace.s6),
              if (_selected.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.s3),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      'Select at least one medication.',
                      style: textTheme.bodyLarge,
                    ),
                  ),
                )
              else if (time != null)
                ..._timeForm(context, time)
              else
                ..._answers(context),
              if (time == null && openMedications != null)
                TextActionButton(
                  text: 'View all medications',
                  onPressed: () {
                    Navigator.pop(context);
                    openMedications();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _timeForm(BuildContext context, DateTime time) {
    final slot = _addsAnother ? null : _dose.slot;
    final record = _addsAnother ? null : _dose.record;
    final taken = record?.takenAt;
    // Without a set time, an open dose of an earlier day and a skipped one belong
    // to their day.
    final only =
        !_addsAnother &&
            slot == null &&
            (_dose.isOpen ? !_isRecent : taken == null)
        ? _dose.day
        : null;
    // One that was taken after its day, such as shortly after midnight, stays
    // between the two.
    final isAfterItsDay =
        slot == null &&
        taken != null &&
        keepsItsDay(scheduled: record!.scheduledAt, taken: taken);
    return [
      if (_addsAnother) ...[
        Text(addsSeparateRecord, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: AppSpace.s4),
      ],
      MomentPicker(
        value: time,
        showsDay: only == null,
        // A scheduled dose belongs to its own day or the one beside it.
        first: slot == null
            ? only ?? (isAfterItsDay ? _dose.day! : DateTime(2000))
            : DateTime(slot.year, slot.month, slot.day - 1),
        last: slot == null
            ? only ?? (isAfterItsDay ? taken : null)
            : DateTime(slot.year, slot.month, slot.day + 1),
        onChanged: (value) => setState(() => _time = value),
      ),
      const SizedBox(height: AppSpace.s4),
      ModernButton(
        text: record?.taken ?? false
            ? 'Save time'
            : markAsTakenLabel(
                _addsAnother ? 1 : _selected.length,
                widget.doses.length,
              ),
        onPressed: () => _saveTime(time),
      ),
      const SizedBox(height: AppSpace.s2),
      TextActionButton(
        text: 'Back',
        onPressed: () => setState(() {
          _time = null;
          _addsAnother = false;
        }),
      ),
    ];
  }

  /// What is left after the record is gone. Only a dose of the schedule is still
  /// in the lists then.
  String get _afterRemoval {
    final store = Singleton();
    final index = store.scheduleIDs.indexOf(_dose.scheduleId);
    final at = _dose.record!.scheduledAt;
    final staysInList =
        index >= 0 &&
        !_dose.isUnscheduled &&
        MedicationSchedule.read(
          MedicationRow(store.schedule[index]),
        ).planned(at, _dose.slot);
    if (!staysInList) return 'This dose will no longer be in your history.';
    final state = DateUtils.isSameDay(at, widget.now)
        ? 'Not recorded yet'
        : 'Not recorded';
    return 'This dose will show as "$state" again.';
  }

  List<Widget> _answers(BuildContext context) {
    final record = _dose.record;
    final slot = _dose.slot;
    final phase = _dose.phaseAt(widget.now);
    final late = phase == DosePhase.overdue;

    final options = <(String, VoidCallback)>[
      if (record == null) ...[
        if (_isRecent)
          (
            late
                ? 'Mark as taken now'
                : markAsTakenLabel(_selected.length, widget.doses.length),
            () => _answer(DoseMark.taken),
          )
        else if (slot == null)
          (markAsTakenLabel(1, 1), _chooseTime),
        if (late)
          (
            'Mark as taken at ${clockTime(context, slot!)}',
            () => _answer(DoseMark.taken, takenAt: slot),
          ),
        if (_isRecent || slot != null) ('Record a different time', _chooseTime),
        ('Mark as skipped', () => _answer(DoseMark.skipped)),
      ] else ...[
        if (record.taken) ...[
          ('Edit time taken', _chooseTime),
          ('Change to skipped', () => _answer(DoseMark.skipped)),
        ] else if (_isRecent) ...[
          ('Change to taken now', () => _answer(DoseMark.taken)),
          ('Record a different time', _chooseTime),
        ] else
          ('Change to taken', _chooseTime),
        // No other dose can be added to a deleted medication.
        if (slot == null && record.taken && !_dose.isDeleted)
          ('Record another dose', () => _chooseTime(another: true)),
        ('Remove dose record', () => _answer(DoseMark.open)),
      ],
    ];
    return [
      for (final (index, (text, onPressed)) in options.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.s3),
          child: ModernButton(
            text: text,
            prefersOneLine: true,
            // No answer is the likely one before the time of the dose.
            isOutlined: index > 0 || phase == DosePhase.later,
            onPressed: onPressed,
          ),
        ),
      if (record != null)
        Text(
          _afterRemoval,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ];
  }
}

/// One medication of a group, with a box that leaves it out.
class _DoseCheck extends StatelessWidget {
  final PlannedDose dose;
  final bool isSelected;
  final ValueChanged<bool> onChanged;

  const _DoseCheck({
    required this.dose,
    required this.isSelected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    void toggle() {
      HapticUtils.selectionClick();
      onChanged(!isSelected);
    }

    return MergeSemantics(
      child: InkWell(
        onTap: toggle,
        borderRadius: BorderRadius.circular(AppRadius.control),
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(vertical: AppSpace.s1),
          child: Row(
            children: [
              Transform.scale(
                scale: math.min(
                  1.8,
                  MediaQuery.textScalerOf(context).scale(1.15),
                ),
                child: Checkbox(value: isSelected, onChanged: (_) => toggle()),
              ),
              const SizedBox(width: AppSpace.s2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WholeWordText(dose.name, style: textTheme.titleSmall),
                    if (dose.details.isNotEmpty)
                      Text(dose.details, style: textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
