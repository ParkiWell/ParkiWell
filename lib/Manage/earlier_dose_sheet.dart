import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark;
import '../home/dose_sheet.dart';
import '../widgets/choice_tile.dart';
import '../home/dose_words.dart';
import '../services/today_plan.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/dose_time_fields.dart';
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart' show SheetTitle;
import 'medication_day.dart';

/// Asks about a dose of [entry] that was taken earlier and has no record: when
/// it was taken, and which scheduled dose it was.
Future<DoseAnswer?> showEarlierDoseSheet(
  BuildContext context,
  MedicationEntry entry,
) {
  HapticUtils.lightImpact();
  return showDoseModal(
    context,
    (context) => _EarlierDose(entry: entry, now: DateTime.now()),
  );
}

/// The scheduled doses without a record that a dose taken at [time] can be:
/// those of its day, and the late ones of the evening before. See
/// [dosesToRecord] for the days before the medication was added.
List<PlannedDose> openDosesAround(
  Singleton singleton,
  String scheduleId,
  DateTime time, {
  required DateTime now,
}) {
  final day = DateTime(time.year, time.month, time.day);
  return [
    for (final offset in [-1, 0])
      for (final dose in dosesToRecord(
        schedule: singleton.schedule,
        scheduleIds: singleton.scheduleIDs,
        doses: singleton.doses,
        scheduleId: scheduleId,
        day: DateTime(day.year, day.month, day.day + offset),
        now: now,
      ))
        if (dose.slot case final slot?
            when !slot.isAfter(now.add(PlannedDose.leadTime)) &&
                (offset == 0 || time.difference(slot) <= TodayPlan.carryOver))
          dose,
  ];
}

class _EarlierDose extends StatefulWidget {
  final MedicationEntry entry;
  final DateTime now;

  const _EarlierDose({required this.entry, required this.now});

  @override
  State<_EarlierDose> createState() => _EarlierDoseState();
}

class _EarlierDoseState extends State<_EarlierDose> {
  final Singleton _store = Singleton();
  late DateTime _time;
  List<PlannedDose> _choices = const [];

  /// The scheduled time of the dose. Null is a dose outside the schedule.
  DateTime? _slot;

  /// True once the person selected a dose. A new time then keeps the selection
  /// as long as it is still offered.
  bool _hasChosen = false;

  @override
  void initState() {
    super.initState();
    final now = widget.now;
    // The last scheduled dose without a record is the likely one.
    final open = openDosesAround(
      _store,
      widget.entry.id,
      now,
      now: now,
    ).where((dose) => !dose.slot!.isAfter(now));
    _setTime(open.isEmpty ? now : open.last.slot!);
  }

  void _setTime(DateTime time) {
    _time = time;
    _choices = openDosesAround(_store, widget.entry.id, time, now: widget.now);
    if (_hasChosen &&
        (_slot == null || _choices.any((dose) => dose.slot == _slot))) {
      return;
    }
    _hasChosen = false;
    Duration distance(PlannedDose dose) => dose.slot!.difference(time).abs();
    _slot = _choices.isEmpty
        ? null
        : _choices.reduce((a, b) => distance(b) < distance(a) ? b : a).slot;
  }

  void _save(DoseMark mark) => Navigator.pop(
    context,
    DoseAnswer(
      [
        PlannedDose(
          scheduleId: widget.entry.id,
          name: widget.entry.name,
          details: widget.entry.details,
          slot: _slot,
        ),
      ],
      mark,
      takenAt: mark == DoseMark.taken ? _time : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('Record an earlier dose'),
        const SizedBox(height: AppSpace.s2),
        Text(widget.entry.name, style: textTheme.bodyLarge),
        const SizedBox(height: AppSpace.s6),
        DoseTimeFields(
          value: _time,
          first: DateTime(2000),
          onChanged: (value) => setState(() => _setTime(value)),
        ),
        if (_choices.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s6),
          Semantics(
            header: true,
            child: Text('Which dose was it?', style: textTheme.titleMedium),
          ),
          const SizedBox(height: AppSpace.s3),
          for (final (label, slot) in [
            for (final dose in _choices)
              (scheduledLabel(context, dose.slot, widget.now), dose.slot),
            ('Not a scheduled dose', null),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.s2),
              child: ChoiceTile(
                label: label,
                selected: _slot == slot,
                onTap: () {
                  HapticUtils.selectionClick();
                  setState(() {
                    _slot = slot;
                    _hasChosen = true;
                  });
                },
              ),
            ),
        ],
        if (_slot == null) ...[
          const SizedBox(height: AppSpace.s4),
          Semantics(
            liveRegion: true,
            child: Text(addsSeparateRecord, style: textTheme.bodyMedium),
          ),
        ],
        const SizedBox(height: AppSpace.s6),
        ModernButton(
          text: 'Mark as taken',
          onPressed: () => _save(DoseMark.taken),
        ),
        if (_slot != null) ...[
          const SizedBox(height: AppSpace.s3),
          ModernButton(
            text: 'Mark as skipped',
            isOutlined: true,
            onPressed: () => _save(DoseMark.skipped),
          ),
        ],
      ],
    );
  }
}
