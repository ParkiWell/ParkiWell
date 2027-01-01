import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark, DoseRecorder;
import '../home/dose_sheet.dart' show DoseAnswer, addsSeparateRecord;
import '../home/dose_words.dart';
import '../home/keeps_height.dart';
import '../services/medication_schedule.dart' show MedicationSchedule;
import '../services/record_rows.dart' show MedicationRow;
import '../services/today_plan.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/choice_tile.dart';
import '../widgets/labeled_field.dart';
import '../widgets/modern_button.dart';
import '../widgets/page_scroll.dart' show bringIntoView;
import '../widgets/segmented_tabs.dart';
import '../widgets/sheet_frame.dart';
import '../widgets/time_wheel.dart' show roundedTime;
import '../widgets/when_field.dart';
import 'dose_mark.dart';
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
  DateTime Function() readClock = DateTime.now,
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
      readClock: readClock,
    ),
  );
  if (answer == null || !context.mounted) return false;
  return recordDoses(
    context,
    recorder,
    answer.doses,
    answer.mark,
    takenAt: answer.takenAt,
    readClock: readClock,
  );
}

/// The doses of one medication on one day, for a sheet that adds a record.
typedef DosesOfDay = ({
  /// The scheduled ones that a record can still be added to. The app may never
  /// have asked for them: see [dosesToRecord].
  List<PlannedDose> open,

  /// The ones that have a record.
  List<PlannedDose> recorded,

  /// The next one of the day, when it is too early to record it here.
  PlannedDose? next,

  /// Whether the schedule has a dose for the day.
  bool isPlanned,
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
  final timed = dosesToRecord(
    schedule: store.schedule,
    scheduleIds: store.scheduleIDs,
    doses: store.doses,
    scheduleId: scheduleId,
    day: day,
    now: now,
  );
  bool isEarly(PlannedDose dose) =>
      dose.slot!.isAfter(now.add(PlannedDose.leadTime));
  final index = store.scheduleIDs.indexOf(scheduleId);
  final schedule = MedicationSchedule.read(
    MedicationRow(store.schedule[index]),
  );
  return (
    open: [
      for (final dose in timed)
        if (!isEarly(dose)) dose,
      for (final dose in all)
        if (dose.isOpen && dose.slot == null) dose,
    ],
    recorded: [
      for (final dose in all)
        if (!dose.isOpen) dose,
    ],
    next: timed.where(isEarly).firstOrNull,
    isPlanned:
        all.any((dose) => dose.slot != null) ||
        schedule.slotsToRecordOn(day).isNotEmpty ||
        schedule.hasAnytimeOn(day),
  );
}

/// How early a dose can have been taken on the day before its own.
const Duration _mostEarly = Duration(hours: 4);

/// The moment that [time] stands for in the record of a dose of [slot].
///
/// A dose of midnight can be taken on the evening before. Only a few hours count
/// as that: 9:00 PM for a dose of 8:00 AM is late on the same day, although the
/// evening before is nearer.
///
/// A dose of the evening can be taken after midnight. So [time] is otherwise on
/// [day] or on the day after it, whichever is nearer to [slot]. With the same
/// distance the later one counts, because more doses are taken late than early.
///
/// The moment can be still to come. The form then refuses it.
DateTime takenMoment(DateTime day, TimeOfDay time, {DateTime? slot}) {
  DateTime on(int offset) =>
      DateTime(day.year, day.month, day.day + offset, time.hour, time.minute);
  final sameDay = on(0);
  if (slot == null) return sameDay;
  final dayBefore = on(-1);
  if (slot.difference(dayBefore) <= _mostEarly) return dayBefore;
  if (!sameDay.isBefore(slot)) return sameDay;
  final nextDay = on(1);
  return nextDay.difference(slot) <= slot.difference(sameDay)
      ? nextDay
      : sameDay;
}

class _RecordDose extends StatefulWidget {
  const _RecordDose({
    required this.medications,
    required this.scheduleId,
    required this.day,
    required this.readClock,
  });

  /// The active ones first.
  final List<MedicationEntry> medications;
  final String? scheduleId;
  final DateTime? day;
  final DateTime Function() readClock;

  @override
  State<_RecordDose> createState() => _RecordDoseState();
}

class _RecordDoseState extends State<_RecordDose> {
  final Singleton _store = Singleton();
  final Map<String, DosesOfDay> _read = {};
  final GlobalKey _reasonKey = GlobalKey();

  /// When the sheet opened. The choices stay the ones of that moment.
  late final DateTime _now = widget.readClock();

  late MedicationEntry _entry;
  late DateTime _day;
  DoseMark _mark = DoseMark.taken;

  /// The scheduled dose that the record is for. Null is an unscheduled one.
  PlannedDose? _dose;

  /// A time other than the suggested one.
  DateTime? _time;

  bool get _isTaken => _mark == DoseMark.taken;
  bool get _isToday => DateUtils.isSameDay(_day, _now);

  DosesOfDay _dosesOf(MedicationEntry entry, DateTime day) => _read.putIfAbsent(
    '${entry.id} ${DateUtils.dateOnly(day)}',
    () => readDosesOfDay(_store, entry.id, day, now: _now),
  );

  @override
  void initState() {
    super.initState();
    final now = _now;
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
        open.where((dose) => !(dose.slot?.isAfter(_now) ?? false)).lastOrNull ??
        open.firstOrNull;
    _resetTime();
  }

  /// The scheduled time of the dose, once it has passed. It is then the likely
  /// time of the record.
  DateTime? get _pastSlot {
    final slot = _dose?.slot;
    return slot == null || slot.isAfter(_now) ? null : slot;
  }

  /// Nobody can guess the time of an unscheduled dose of an earlier day.
  void _resetTime() => _time = _pastSlot != null || _isToday
      ? null
      : takenMoment(_day, TimeOfDay.fromDateTime(roundedTime(_now)));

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
    // "Now" has no time here. The sheet can be open for a while, and the record
    // gets the time at which it is saved.
    final takenAt = _isTaken ? _time ?? _pastSlot : null;
    final canSave = _isTaken
        ? takenAt == null ||
              MomentPicker.isValid(takenAt, now: widget.readClock())
        : _dose != null;
    if (!canSave) {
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

  /// Why there is no dose to mark as skipped, and when the next one is.
  String _nothingToSkip(BuildContext context) {
    final doses = _dosesOf(_entry, _day);
    if (doses.next?.slot case final slot?) {
      return "There's no dose to mark as skipped right now. The next one is "
          'scheduled for ${clockTime(context, slot)}.';
    }
    if (doses.isPlanned) {
      return "You've already recorded all scheduled doses for this day.";
    }
    if (!_isToday) return 'No dose was scheduled on this day.';
    final later = laterDose(
      schedule: _store.schedule,
      scheduleIds: _store.scheduleIDs,
      scheduleId: _entry.id,
      now: _now,
    );
    return [
      'No dose is scheduled today.',
      if (later != null)
        'The next one is ${laterDoseTime(context, later, _now)}.',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (:open, :recorded, next: _, isPlanned: _) = _dosesOf(_entry, _day);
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
      // A choice changes how much follows it. The sheet takes the whole height
      // from the start and its content never gets shorter, so the choices stay
      // under the finger.
      child: Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          child: KeepsHeight(
            isOn: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.medications.length > 1)
                  FilterField(
                    label: 'Medication',
                    value: _entry.name,
                    detail: _entry.details.isEmpty ? null : _entry.details,
                    onTap: _chooseMedication,
                  )
                else ...[
                  WholeWordText(_entry.name, style: textTheme.titleMedium),
                  if (_entry.details.isNotEmpty)
                    WholeWordText(_entry.details, style: textTheme.bodyMedium),
                ],
                gap,
                DayField(
                  value: _day,
                  readClock: widget.readClock,
                  onChanged: (day) => setState(() {
                    _day = DateUtils.dateOnly(day);
                    _suggestDose();
                  }),
                ),
                gap,
                // It stands above the doses, because one of its answers changes how
                // many there are.
                SegmentedTabs(
                  labels: const ['Taken', 'Skipped'],
                  index: _isTaken ? 0 : 1,
                  isAnswer: true,
                  onChanged: (index) => _change(() {
                    _mark = index == 0 ? DoseMark.taken : DoseMark.skipped;
                    // Only a scheduled dose can be skipped.
                    if (!_isTaken && _dose == null) _suggestDose();
                  }),
                ),
                if (open.isNotEmpty || recorded.isNotEmpty) ...[
                  gap,
                  _buildDoses(context, open: open, recorded: recorded),
                ],
                if (open.isEmpty && !_isTaken) ...[
                  gap,
                  Semantics(
                    key: _reasonKey,
                    liveRegion: true,
                    child: Text(
                      _nothingToSkip(context),
                      style: textTheme.bodyLarge,
                    ),
                  ),
                ],
                if (_isTaken) ...[
                  if (_dose == null && !_entry.isAsNeeded) ...[
                    const SizedBox(height: AppSpace.s4),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        addsSeparateRecord,
                        style: textTheme.bodyMedium,
                      ),
                    ),
                  ],
                  gap,
                  _buildTime(context),
                ],
                if (buttonScrolls) ...[gap, save],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The day in the order of its times. What it already has stands between the
  /// doses to choose from, so nobody records a dose twice without having seen it.
  Widget _buildDoses(
    BuildContext context, {
    required List<PlannedDose> open,
    required List<PlannedDose> recorded,
  }) {
    DateTime momentOf(PlannedDose dose) =>
        dose.slot ?? dose.record?.takenAt ?? DateTime(9999);
    final canChoose = open.isNotEmpty || _isTaken;
    // With large text, a page of recorded doses would stand before the first one
    // to choose. They then take one or two sentences above the choices, unless
    // one of them has no time that could stand there.
    final namesRecorded =
        usesLargeText(context) &&
        recorded.length > 1 &&
        canChoose &&
        recorded.every(
          (dose) => (dose.isTaken ? dose.record?.takenAt : dose.slot) != null,
        );
    final doses = [if (!namesRecorded) ...recorded, ...open]
      ..sort((a, b) => momentOf(a).compareTo(momentOf(b)));
    final field = LabeledField(
      label: canChoose ? 'Which dose is this?' : 'Already recorded',
      isGroup: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(
            color: context.colors.border,
            width: AppEdge.control,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.control),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final dose in doses)
                _DayDose(
                  name: switch (dose) {
                    PlannedDose(:final slot?) => clockTime(context, slot),
                    PlannedDose(isUnscheduled: true) => unscheduledDose,
                    _ => scheduledLabel(context, null, _now, day: _day),
                  },
                  state: doseStatus(context, dose, _now),
                  phase: dose.isOpen ? null : dose.phaseAt(_now),
                  isSelected: dose.isOpen && dose.key == _dose?.key,
                  onTap: () => _chooseDose(dose),
                ),
              if (_isTaken)
                _DayDose(
                  name: unscheduledDose,
                  isSelected: _dose == null,
                  onTap: () => _chooseDose(null),
                ),
            ],
          ),
        ),
      ),
    );
    if (!namesRecorded) return field;
    final inOrder = [...recorded]
      ..sort((a, b) => momentOf(a).compareTo(momentOf(b)));
    final taken = [
      for (final dose in inOrder)
        if (dose.isTaken) _takenTime(context, dose),
    ];
    final skipped = [
      for (final dose in inOrder)
        if (!dose.isTaken) clockTime(context, dose.slot!),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final sentence in [
          if (taken.isNotEmpty) 'Already taken at ${joinWords(taken)}',
          if (skipped.isNotEmpty) 'Already skipped: ${joinWords(skipped)}',
        ]) ...[
          Text(sentence, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: AppSpace.s3),
        ],
        field,
      ],
    );
  }

  /// When [dose] was taken, with the day when it is another one than planned.
  String _takenTime(BuildContext context, PlannedDose dose) {
    final record = dose.record!;
    final at = record.takenAt!;
    return [
      clockTime(context, at),
      if (!DateUtils.isSameDay(at, record.scheduledAt))
        'on ${shortDate(at, _now)}',
      if (dose.isUnscheduled) '(unscheduled)',
    ].join(' ');
  }

  void _chooseDose(PlannedDose? dose) => _change(() {
    _dose = dose;
    _resetTime();
  });

  Widget _buildTime(BuildContext context) {
    final planned = _pastSlot;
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
      child: planned == null && !_isToday
          ? MomentPicker(
              value: _time!,
              showsDay: false,
              readClock: widget.readClock,
              onChanged: set,
            )
          : WhenField(
              suggestion: planned == null
                  ? WhenField.now
                  : clockTime(context, planned),
              value: _time,
              startAt: () => planned ?? roundedTime(widget.readClock()),
              showsDay: false,
              readClock: widget.readClock,
              onChanged: set,
            ),
    );
  }
}

/// One dose of the day: its time, and what is known about it in a column of its
/// own. An open dose can be chosen. A recorded one shows its mark and takes no
/// tap.
class _DayDose extends StatelessWidget {
  const _DayDose({
    required this.name,
    required this.isSelected,
    required this.onTap,
    this.state,
    this.phase,
  });

  final String name;
  final String? state;

  /// What was recorded. Null for a dose to choose.
  final DosePhase? phase;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final phase = this.phase;
    final canChoose = phase == null;
    final ink = ChoiceSurface.foregroundOf(context, isSelected: isSelected);
    final row = Container(
      constraints: BoxConstraints(
        minHeight: canChoose ? AppSpace.target : AppSpace.s12 - AppSpace.s2,
      ),
      color: isSelected ? colors.primaryTint : null,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s3,
        vertical: AppSpace.s2,
      ),
      child: Row(
        children: [
          SizedBox(
            width: DosePhaseMark.extentOf(context),
            child: phase == null
                ? ChoiceMark(isSelected: isSelected)
                : DosePhaseMark(phase),
          ),
          const SizedBox(width: AppSpace.s3),
          Expanded(
            child: Flex(
              direction: usesLargeText(context)
                  ? Axis.vertical
                  : Axis.horizontal,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: usesLargeText(context)
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                Flexible(
                  fit: usesLargeText(context) ? FlexFit.loose : FlexFit.tight,
                  child: WholeWordText(
                    name,
                    style: canChoose
                        ? textTheme.titleSmall?.copyWith(
                            color: ink,
                            fontWeight: isSelected ? FontWeight.w700 : null,
                          )
                        : textTheme.bodyMedium,
                  ),
                ),
                if (state case final state?)
                  WholeWordText(
                    state,
                    style: textTheme.bodyMedium?.copyWith(
                      color: phase == DosePhase.taken
                          ? colors.medication
                          : isSelected
                          ? ink
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    final label = [name, ?state].join(', ');
    return canChoose
        ? Semantics(
            container: true,
            button: true,
            checked: isSelected,
            inMutuallyExclusiveGroup: true,
            label: label,
            onTap: onTap,
            excludeSemantics: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap, child: row),
            ),
          )
        : Semantics(
            container: true,
            label: label,
            excludeSemantics: true,
            child: row,
          );
  }
}
