import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark;
import '../home/dose_week_chart.dart' show DoseDaysChart;
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/updates_while_shown.dart';
import 'confirm_delete.dart';
import 'dose_day_listener.dart';
import 'dose_hero.dart';
import 'dose_history_screen.dart';
import 'dose_thread.dart';
import 'earlier_dose_sheet.dart';
import 'editSchedule.dart';
import 'health_records.dart';
import 'medication_day.dart';
import 'record_doses.dart';

/// One medication: its next dose, its schedule, and its recent doses.
class MedicationDetailScreen extends StatefulWidget {
  final String scheduleId;

  const MedicationDetailScreen({super.key, required this.scheduleId});

  @override
  State<MedicationDetailScreen> createState() => _MedicationDetailScreenState();
}

class _MedicationDetailScreenState extends State<MedicationDetailScreen>
    with UpdatesWhileShown, HealthRecordsListener, DoseDayListener {
  /// Earlier doses on this page. The others are in the dose history.
  static const int _earlierShown = 5;

  /// Null after the medication was deleted, here or on another device.
  MedicationEntry? _entry;
  List<DoseDay> _week = const [];
  LaterDose? _upNext;

  /// The recorded doses before today, which has its own section.
  List<PlannedDose> _earlier = const [];

  @override
  Iterable<PlannedDose> selectDoses(MedicationDay all) =>
      all.forSchedule(widget.scheduleId);

  @override
  void readRecords() {
    readDoses();
    final entry = _entry = MedicationEntry.find(singleton, widget.scheduleId);
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    _upNext = laterDose(
      schedule: singleton.schedule,
      scheduleIds: singleton.scheduleIDs,
      scheduleId: widget.scheduleId,
      now: now,
    );
    final history = doseHistory(singleton, widget.scheduleId);
    _earlier = [
      if (entry != null)
        for (final record
            in history
                .where((record) => record.scheduledAt.isBefore(today))
                .take(_earlierShown))
          PlannedDose(
            scheduleId: entry.id,
            name: record.name ?? entry.name,
            slot: record.slot,
            record: record,
          ),
    ];
    _week = history.isEmpty
        ? const []
        : doseDays(
            schedule: singleton.schedule,
            scheduleIds: singleton.scheduleIDs,
            doses: singleton.doses,
            scheduleId: widget.scheduleId,
            first: DateTime(today.year, today.month, today.day - 6),
            count: 7,
            now: now,
          );
  }

  void _markTaken(List<PlannedDose> doses) =>
      recordDoses(context, recorder, doses, DoseMark.taken);

  void _askAbout(List<PlannedDose> doses) => askAboutDoses(
    context,
    recorder,
    doses,
    onOpenMedications: () => Navigator.of(context).pushNamed('/scheduleScreen'),
  );

  /// Records a dose that has no place in today's plan: a further dose of an
  /// unscheduled medication, or one taken on a day off.
  void _recordExtra(MedicationEntry entry) => recordDoses(context, recorder, [
    PlannedDose(scheduleId: entry.id, name: entry.name, details: entry.details),
  ], DoseMark.taken);

  Future<void> _recordEarlier(MedicationEntry entry) async {
    final answer = await showEarlierDoseSheet(context, entry);
    if (answer == null || !mounted) return;
    await recordDoses(
      context,
      recorder,
      answer.doses,
      answer.mark,
      takenAt: answer.takenAt,
    );
  }

  void _openHistory() {
    HapticUtils.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DoseHistoryScreen(scheduleId: widget.scheduleId),
      ),
    );
  }

  void _edit() {
    HapticUtils.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EditScheduleScreen(scheduleId: widget.scheduleId),
      ),
    );
  }

  Future<void> _delete(String name) async {
    HapticUtils.lightImpact();
    final confirmed = await confirmDelete(
      context,
      title: 'Delete $name?',
      message:
          'This deletes its schedule and reminders. Doses you recorded stay in '
          'your dose history, where you can still correct them.',
      keepLabel: 'Keep medication',
    );
    if (!confirmed || !mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await singleton.deleteScheduleEntryById(widget.scheduleId);
    if (!deleted) {
      HapticUtils.error();
      showAppMessageOn(messenger, "Couldn't delete the medication. Try again.");
      return;
    }
    HapticUtils.mediumImpact();
    showAppMessageOn(messenger, '$name deleted');
    if (mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    return AppPage(
      title: 'Medication',
      body: Builder(
        builder: (context) => entry == null
            ? Center(
                child: Text(
                  'This medication was deleted.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              )
            : _buildEntry(context, entry),
      ),
    );
  }

  Widget _buildEntry(BuildContext context, MedicationEntry entry) {
    final textTheme = Theme.of(context).textTheme;
    final hasPlan = day.doses.isNotEmpty;
    // A medication without dose times can be taken again on the same day.
    final canRecordExtra =
        !recorder.isSettling &&
        (!hasPlan || (entry.times.isEmpty && day.isComplete));
    // The card already shows a dose that needs a record now.
    final onCard = moment?.phase == DosePhase.later
        ? const <PlannedDose>[]
        : moment?.doses ?? const [];
    final others = [
      for (final dose in day.doses)
        if (!onCard.any((shown) => shown.key == dose.key)) dose,
    ];

    return PageScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(entry.name, style: textTheme.headlineMedium),
          ),
          if (entry.details.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s1),
            Text(entry.details, style: textTheme.bodyMedium),
          ],
          const SizedBox(height: AppSpace.s6),
          DoseHero(
            moment: moment,
            settled: settled,
            day: day,
            upNext: _upNext,
            showName: false,
            onTaken: _markTaken,
            onMore: _askAbout,
          ),
          if (canRecordExtra) ...[
            const SizedBox(height: AppSpace.s3),
            ModernButton(
              text: hasPlan
                  ? 'Mark another dose as taken'
                  : 'Mark a dose as taken',
              isOutlined: true,
              onPressed: () => _recordExtra(entry),
            ),
          ],
          if (others.isNotEmpty) ...[
            const SizedBox(height: AppSpace.section),
            const SectionHeading(title: "Today's doses"),
            const SizedBox(height: AppSpace.heading),
            DoseThread(
              doses: others,
              showName: false,
              animate: recorder.isSettling,
              onTaken: (dose) => _markTaken([dose]),
              onOpen: (dose) => _askAbout([dose]),
            ),
          ],
          const SizedBox(height: AppSpace.section),
          const SectionHeading(title: 'Schedule'),
          const SizedBox(height: AppSpace.s2),
          Text(
            describeDaysAndTimes(
              context,
              weekdays: entry.weekdays,
              times: entry.times,
              daysText: entry.daysText,
            ),
            style: textTheme.bodyLarge,
          ),
          if (_week.isNotEmpty) ...[
            const SizedBox(height: AppSpace.section),
            const SectionHeading(title: 'Last 7 days'),
            const SizedBox(height: AppSpace.s2),
            DoseDaysChart(days: _week, now: DateTime.now()),
          ],
          const SizedBox(height: AppSpace.section),
          const SectionHeading(title: 'Earlier doses'),
          const SizedBox(height: AppSpace.heading),
          ModernButton(
            text: 'Record an earlier dose',
            icon: AppIcons.add,
            isOutlined: true,
            onPressed: () => _recordEarlier(entry),
          ),
          if (_earlier.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s2),
            for (final (index, dose) in _earlier.indexed) ...[
              if (index == 0 ||
                  !DateUtils.isSameDay(
                    _earlier[index - 1].record!.scheduledAt,
                    dose.record!.scheduledAt,
                  ))
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.s4),
                  // Each row reads its day aloud.
                  child: ExcludeSemantics(
                    child: Text(
                      shortDayLabel(dose.record!.scheduledAt, DateTime.now()),
                      style: textTheme.titleSmall,
                    ),
                  ),
                ),
              DoseHistoryRow(
                dose,
                showsName: false,
                onOpen: () => askAboutDoses(context, recorder, [dose]),
              ),
            ],
            const SizedBox(height: AppSpace.s2),
            Center(
              child: TextActionButton(
                text: 'View dose history',
                onPressed: _openHistory,
              ),
            ),
          ],
          const SizedBox(height: AppSpace.section),
          ModernButton(
            text: 'Edit medication',
            icon: AppIcons.edit,
            isOutlined: true,
            onPressed: _edit,
          ),
          const SizedBox(height: AppSpace.tight),
          TextActionButton(
            text: 'Delete medication',
            icon: AppIcons.delete,
            isDestructive: true,
            onPressed: () => _delete(entry.name),
          ),
        ],
      ),
    );
  }
}
