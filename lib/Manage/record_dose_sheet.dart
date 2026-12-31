import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark, DoseRecorder;
import '../home/dose_sheet.dart' show DoseAnswer, addsSeparateRecord;
import '../home/dose_words.dart';
import '../services/today_plan.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/choice_tile.dart';
import '../widgets/labeled_field.dart';
import '../widgets/modern_button.dart';
import '../widgets/page_scroll.dart' show bringIntoView;
import '../widgets/sheet_frame.dart';
import '../widgets/time_wheel.dart' show roundedTime;
import '../widgets/when_field.dart';
import 'medication_day.dart';
import 'record_doses.dart';
import 'record_filter.dart';

/// Asks about any dose, of any day and any medication, and records the answer.
/// With [scheduleId] and [day] the sheet starts there. Completes with true when a
/// dose was saved.
Future<bool> recordAnyDose(
  BuildContext context,
  DoseRecorder recorder, {
  String? scheduleId,
  DateTime? day,
}) async {
  if (recorder.isSettling) return false;
  final medications = MedicationEntry.readAll(Singleton());
  if (medications.isEmpty) return false;
  HapticUtils.lightImpact();
  final answer = await showAppSheet<DoseAnswer>(
    context: context,
    builder: (_) => _RecordDose(
      medications: [
        ...medications.where((entry) => !entry.isStopped),
        ...medications.where((entry) => entry.isStopped),
      ],
      scheduleId: scheduleId,
      day: day,
      now: DateTime.now(),
    ),
  );
  if (answer == null || !context.mounted) return false;
  return recordDoses(
    context,
    recorder,
    answer.doses,
    answer.mark,
    takenAt: answer.takenAt,
  );
}

/// The doses of one medication on one day, for a sheet that adds a record.
typedef DosesOfDay = ({
  /// The scheduled ones that a record can still be added to. The app may never
  /// have asked for them: see [dosesToRecord].
  List<PlannedDose> open,

  /// The ones that have a record.
  List<PlannedDose> recorded,
});

DosesOfDay readDosesOfDay(
  Singleton store,
  String scheduleId,
  DateTime day, {
  required DateTime now,
}) {
  final all = dosesOfMedication(
    schedule: store.schedule,
    scheduleIds: store.scheduleIDs,
    doses: store.doses,
    scheduleId: scheduleId,
    day: day,
    now: now,
  );
  return (
    open: [
      for (final dose in dosesToRecord(
        schedule: store.schedule,
        scheduleIds: store.scheduleIDs,
        doses: store.doses,
        scheduleId: scheduleId,
        day: day,
        now: now,
      ))
        if (!dose.slot!.isAfter(now.add(PlannedDose.leadTime))) dose,
      for (final dose in all)
        if (dose.isOpen && dose.slot == null) dose,
    ],
    recorded: [
      for (final dose in all)
        if (!dose.isOpen) dose,
    ],
  );
}

/// The moment that [time] stands for in the record of a dose of [slot]. A dose of
/// the evening that was taken after midnight was taken on the next day.
DateTime takenMoment(DateTime day, TimeOfDay time, {DateTime? slot}) {
  DateTime on(int offset) =>
      DateTime(day.year, day.month, day.day + offset, time.hour, time.minute);
  final sameDay = on(0);
  if (slot == null || !sameDay.isBefore(slot)) return sameDay;
  final nextDay = on(1);
  return nextDay.difference(slot) <= TodayPlan.carryOver ? nextDay : sameDay;
}

class _RecordDose extends StatefulWidget {
  const _RecordDose({
    required this.medications,
    required this.scheduleId,
    required this.day,
    required this.now,
  });

  /// The active ones first.
  final List<MedicationEntry> medications;
  final String? scheduleId;
  final DateTime? day;
  final DateTime now;

  @override
  State<_RecordDose> createState() => _RecordDoseState();
}

class _RecordDoseState extends State<_RecordDose> {
  final Singleton _store = Singleton();
  final Map<String, DosesOfDay> _read = {};
  final GlobalKey _reasonKey = GlobalKey();

  late MedicationEntry _entry;
  late DateTime _day;
  DoseMark _mark = DoseMark.taken;

  /// The scheduled dose that the record is for. Null is an unscheduled one.
  PlannedDose? _dose;

  /// A time other than the suggested one.
  DateTime? _time;

  bool get _isTaken => _mark == DoseMark.taken;
  bool get _isToday => DateUtils.isSameDay(_day, widget.now);

  DosesOfDay _dosesOf(MedicationEntry entry, DateTime day) => _read.putIfAbsent(
    '${entry.id} ${DateUtils.dateOnly(day)}',
    () => readDosesOfDay(_store, entry.id, day, now: widget.now),
  );

  @override
  void initState() {
    super.initState();
    final now = widget.now;
    final days = [
      widget.day ?? now,
      if (widget.day == null) DateTime(now.year, now.month, now.day - 1),
    ];
    final asked = widget.medications
        .where((entry) => entry.id == widget.scheduleId)
        .firstOrNull;
    // The scheduled dose whose time passed last is the likely one. One of
    // yesterday counts only shortly after midnight, so that nobody records on
    // another day without noticing.
    PlannedDose? latest;
    for (final entry
        in asked != null
            ? [asked]
            : widget.medications.where((entry) => !entry.isStopped)) {
      for (final day in days) {
        for (final dose in _dosesOf(entry, day).open) {
          final slot = dose.slot;
          if (slot == null || slot.isAfter(now)) continue;
          if (widget.day == null &&
              !DateUtils.isSameDay(slot, now) &&
              now.difference(slot) > TodayPlan.carryOver) {
            continue;
          }
          if (latest == null || slot.isAfter(latest.slot!)) latest = dose;
        }
      }
    }
    _entry =
        asked ??
        widget.medications
            .where((entry) => entry.id == latest?.scheduleId)
            .firstOrNull ??
        widget.medications.first;
    _day = DateUtils.dateOnly(latest?.slot ?? days.first);
    _suggestDose();
  }

  /// Selects the scheduled dose of the day whose time passed last.
  void _suggestDose() {
    final open = _dosesOf(_entry, _day).open;
    _dose =
        open
            .where((dose) => !(dose.slot?.isAfter(widget.now) ?? false))
            .lastOrNull ??
        open.firstOrNull;
    _resetTime();
  }

  /// The likely time of the record. Null when nobody can guess it: an
  /// unscheduled dose of an earlier day.
  DateTime? get _suggestedTime {
    final slot = _dose?.slot;
    if (slot != null && !slot.isAfter(widget.now)) return slot;
    return _isToday ? widget.now : null;
  }

  void _resetTime() => _time = _suggestedTime != null
      ? null
      : takenMoment(_day, TimeOfDay.fromDateTime(roundedTime(widget.now)));

  void _change(VoidCallback change) {
    HapticUtils.selectionClick();
    setState(change);
  }

  Future<void> _chooseMedication() async {
    final chosen = await showFilterSheet<String>(
      context,
      title: 'Medication',
      selected: _entry.id,
      options: [
        for (final entry in widget.medications)
          FilterOption(
            entry.id,
            entry.name,
            detail: entry.isStopped
                ? 'Inactive'
                : entry.details.isEmpty
                ? null
                : entry.details,
          ),
      ],
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _entry = widget.medications.firstWhere(
        (entry) => entry.id == chosen.value,
      );
      _suggestDose();
    });
  }

  void _save() {
    final takenAt = _isTaken ? _time ?? _suggestedTime! : null;
    if (takenAt == null ? _dose == null : !MomentPicker.isValid(takenAt)) {
      // The sheet already says what stands in the way.
      HapticUtils.error();
      bringIntoView(() => _reasonKey.currentContext);
      return;
    }
    Navigator.pop(
      context,
      DoseAnswer(
        [
          _dose ??
              // Without a day the store takes it as one more dose, which belongs
              // to the day it was taken on.
              PlannedDose(
                scheduleId: _entry.id,
                name: _entry.name,
                details: _entry.details,
              ),
        ],
        _mark,
        takenAt: takenAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (:open, :recorded) = _dosesOf(_entry, _day);
    const gap = SizedBox(height: AppSpace.s4);
    final save = ModernButton(
      text: _isTaken ? 'Mark as taken' : 'Mark as skipped',
      prefersOneLine: true,
      onPressed: _save,
    );
    // A small phone and large text have no room for all choices at once. The
    // button then follows the last one, so nobody saves a day or a time without
    // having seen it.
    final buttonScrolls =
        usesLargeText(context) || MediaQuery.sizeOf(context).height < 700;
    return SheetFrame(
      title: 'Record a dose',
      action: buttonScrolls ? null : save,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.medications.length > 1)
              FilterField(
                label: 'Medication',
                value: _entry.name,
                onTap: _chooseMedication,
              )
            else
              WholeWordText(_entry.name, style: textTheme.titleMedium),
            if (_entry.details.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.s1),
                child: Text(_entry.details, style: textTheme.bodyMedium),
              ),
            const SizedBox(height: AppSpace.s4),
            ChoiceGrid(
              columns: 2,
              minCellWidth: 110,
              children: [
                for (final (label, mark) in const [
                  ('Taken', DoseMark.taken),
                  ('Skipped', DoseMark.skipped),
                ])
                  ChoiceTile(
                    label: label,
                    selected: _mark == mark,
                    onTap: () => _change(() {
                      _mark = mark;
                      // Only a scheduled dose can be skipped.
                      if (!_isTaken && _dose == null) _suggestDose();
                    }),
                  ),
              ],
            ),
            gap,
            LabeledField(
              label: 'Day',
              isGroup: true,
              child: DayField(
                value: _day,
                onChanged: (day) => setState(() {
                  _day = DateUtils.dateOnly(day);
                  _suggestDose();
                }),
              ),
            ),
            if (recorded.isNotEmpty) ...[
              const SizedBox(height: AppSpace.s4),
              _Recorded(recorded, now: widget.now),
            ],
            if (open.isNotEmpty) ...[
              gap,
              _buildDoses(context, open),
            ] else if (!_isTaken) ...[
              const SizedBox(height: AppSpace.s4),
              Semantics(
                key: _reasonKey,
                liveRegion: true,
                child: Text(
                  recorded.isEmpty
                      ? 'No dose was scheduled on this day.'
                      : 'Every dose scheduled for this day is already recorded.',
                  style: textTheme.bodyLarge,
                ),
              ),
            ],
            if (_isTaken) ...[
              if (_dose == null && !_entry.isAsNeeded) ...[
                const SizedBox(height: AppSpace.s4),
                Semantics(
                  liveRegion: true,
                  child: Text(addsSeparateRecord, style: textTheme.bodyMedium),
                ),
              ],
              gap,
              _buildTime(context),
            ],
            if (buttonScrolls) ...[gap, save],
          ],
        ),
      ),
    );
  }

  // Short rows keep the time below them in view.
  Widget _buildDoses(BuildContext context, List<PlannedDose> open) =>
      LabeledField(
        label: 'Which scheduled dose is this for?',
        isGroup: true,
        child: ChoiceGrid(
          columns: 3,
          minCellWidth: 100,
          widensLast: _isTaken,
          children: [
            for (final dose in [...open, if (_isTaken) null])
              ChoiceTile(
                label: switch (dose) {
                  null => unscheduledDose,
                  PlannedDose(:final slot?) => clockTime(context, slot),
                  _ => scheduledLabel(context, null, widget.now, day: _day),
                },
                selected: dose?.key == _dose?.key,
                onTap: () => _change(() {
                  _dose = dose;
                  _resetTime();
                }),
              ),
          ],
        ),
      );

  Widget _buildTime(BuildContext context) {
    final suggested = _suggestedTime;
    final slot = _dose?.slot;
    void set(DateTime? time) => setState(() {
      _time = time == null
          ? null
          : takenMoment(_day, TimeOfDay.fromDateTime(time), slot: slot);
    });
    return LabeledField(
      key: _reasonKey,
      label: 'Time taken',
      isGroup: true,
      child: suggested == null
          ? MomentPicker(value: _time!, showsDay: false, onChanged: set)
          : WhenField(
              suggestion: suggested == slot
                  ? clockTime(context, suggested)
                  : 'Now',
              value: _time,
              startAt: () =>
                  suggested == slot ? suggested : roundedTime(widget.now),
              showsDay: false,
              onChanged: set,
            ),
    );
  }
}

/// What the day already has, so that nobody records a dose twice without having
/// seen it.
class _Recorded extends StatelessWidget {
  const _Recorded(this.doses, {required this.now});

  final List<PlannedDose> doses;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Already recorded', style: textTheme.titleSmall),
          for (final dose in doses)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.hair),
              child: MetadataLine([
                if (dose.slot case final slot?)
                  '${clockTime(context, slot)} dose'
                else if (dose.isUnscheduled)
                  unscheduledDose,
                recordLabel(context, dose.record!, now),
              ]),
            ),
        ],
      ),
    );
  }
}
