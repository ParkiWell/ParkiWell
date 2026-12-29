import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark, doseAlreadyRecorded;
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'confirm_delete.dart';
import 'day_words.dart';
import 'dose_day_listener.dart';
import 'dose_hero.dart';
import 'dose_thread.dart';
import 'dose_week.dart';
import 'editSchedule.dart';
import 'health_records.dart';
import 'medication_day.dart';
import 'settling_recorder.dart';

/// One medication: its next dose, its schedule, and its recent doses.
class MedicationDetailScreen extends StatefulWidget {
  final String scheduleId;

  const MedicationDetailScreen({super.key, required this.scheduleId});

  @override
  State<MedicationDetailScreen> createState() => _MedicationDetailScreenState();
}

class _MedicationDetailScreenState extends State<MedicationDetailScreen>
    with HealthRecordsListener, DoseDayListener {
  static const int _historyStep = 7;

  /// Null after the medication was deleted, here or on another device.
  MedicationEntry? _entry;
  List<DoseRecord> _history = const [];

  /// The part of the history before today, which has its own section.
  List<DoseRecord> _earlier = const [];
  int _historyShown = _historyStep;

  @override
  Iterable<PlannedDose> selectDoses(MedicationDay all) =>
      all.forSchedule(widget.scheduleId);

  @override
  void readRecords() {
    readDoses();
    _entry = MedicationEntry.find(singleton, widget.scheduleId);
    _history = doseHistory(singleton, widget.scheduleId);
    final today = DateUtils.dateOnly(DateTime.now());
    _earlier = _history
        .where((record) => record.scheduledAt.isBefore(today))
        .toList();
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
  void _recordExtra(MedicationEntry entry) => recordDoses(
    context,
    recorder,
    [
      PlannedDose(
        scheduleId: entry.id,
        name: entry.name,
        details: entry.details,
      ),
    ],
    DoseMark.taken,
    failure: doseAlreadyRecorded,
  );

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
      message: 'This permanently deletes its schedule and reminders.',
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

    return SingleChildScrollView(
      padding: pagePadding(context),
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
            upNext: NextDose.after([entry], DateTime.now()),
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
          if (_history.isNotEmpty) ...[
            const SizedBox(height: AppSpace.section),
            const SectionHeading(title: 'Last 7 days'),
            const SizedBox(height: AppSpace.s4),
            DoseWeek(entry: entry, records: _history),
          ],
          if (_earlier.isNotEmpty) ...[
            const SizedBox(height: AppSpace.section),
            const SectionHeading(title: 'Earlier doses'),
            const SizedBox(height: AppSpace.s1),
            for (final record in _earlier.take(_historyShown))
              _HistoryRow(record, hasTimes: entry.times.isNotEmpty),
            if (_earlier.length > _historyShown)
              Center(
                child: TextActionButton(
                  text: 'View earlier doses',
                  onPressed: () => setState(() {
                    _historyShown = math.min(
                      _historyShown + _historyStep * 4,
                      _earlier.length,
                    );
                  }),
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

/// One recorded dose: when it was scheduled, and what was recorded.
class _HistoryRow extends StatelessWidget {
  final DoseRecord record;

  /// False when the medication has no set times. The first time is then the
  /// moment of the record.
  final bool hasTimes;

  const _HistoryRow(this.record, {required this.hasTimes});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final at = record.takenAt;
    final status = !record.taken
        ? 'Skipped'
        : at == null || !hasTimes
        ? 'Taken'
        : 'Taken at ${clockTime(context, at)}';

    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
        child: AdaptiveRow(
          stackedGap: 0,
          trailing: Text(
            status,
            style: textTheme.bodyMedium?.copyWith(
              color: record.taken ? colors.medication : null,
            ),
          ),
          child: Text(
            '${shortDayLabel(record.scheduledAt, DateTime.now())}, '
            '${clockTime(context, record.scheduledAt)}',
            style: textTheme.bodyMedium?.copyWith(color: colors.textPrimary),
          ),
        ),
      ),
    );
  }
}
