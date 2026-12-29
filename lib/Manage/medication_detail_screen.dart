import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark;
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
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

  void _record(List<PlannedDose> doses, DoseMark mark) =>
      recordDoses(context, recorder, doses, mark);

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
      message: 'Its schedule and reminders are removed for good.',
    );
    if (!confirmed || !mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
    final deleted = await singleton.deleteScheduleEntryById(widget.scheduleId);
    if (!deleted) {
      HapticUtils.error();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('This medication was not deleted. Try again.'),
        ),
      );
      return;
    }
    HapticUtils.mediumImpact();
    messenger.showSnackBar(SnackBar(content: Text('$name deleted.')));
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
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final upNext = NextDose.after([entry], DateTime.now())?.describe(context);
    final hasPlan = day.doses.isNotEmpty;
    // A medication without dose times can be taken again on the same day.
    final canRecordExtra =
        !recorder.isSettling &&
        (!hasPlan || (entry.times.isEmpty && day.isComplete));

    return SingleChildScrollView(
      padding: pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              entry.name,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.6),
              style: textTheme.headlineLarge,
            ),
          ),
          if (entry.details.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              entry.details,
              style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: 24),
          if (hasPlan)
            DoseHero(
              moment: moment,
              settled: settled,
              isComplete: day.isComplete,
              upNext: upNext,
              showName: false,
              onTaken: (doses) => _record(doses, DoseMark.taken),
              onSkipped: (doses) => _record(doses, DoseMark.skipped),
            )
          else if (upNext != null)
            Text(upNext, style: textTheme.titleLarge),
          if (canRecordExtra) ...[
            const SizedBox(height: AppSpace.tight),
            ModernButton(
              text: hasPlan ? 'Record another dose' : 'Record a dose now',
              isOutlined: true,
              onPressed: () => _recordExtra(entry),
            ),
          ],
          if (day.doses.length > 1 || day.doses.any((d) => !d.isOpen)) ...[
            const SizedBox(height: AppSpace.section),
            const SectionHeading(title: 'Today'),
            const SizedBox(height: 14),
            DoseThread(
              doses: day.doses,
              showName: false,
              animate: recorder.isSettling,
              onTaken: (dose) => _record([dose], DoseMark.taken),
              onOpen: (dose) => askAboutDose(
                context,
                recorder,
                dose,
                onOpenMedications: () =>
                    Navigator.of(context).pushNamed('/scheduleScreen'),
              ),
            ),
          ],
          const SizedBox(height: AppSpace.section),
          const SectionHeading(title: 'Schedule'),
          const SizedBox(height: 8),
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
            const SizedBox(height: 18),
            DoseWeek(entry: entry, records: _history),
            const SizedBox(height: 20),
            for (final record in _earlier.take(_historyShown))
              _HistoryRow(record),
            if (_earlier.length > _historyShown)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(64, 52),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  onPressed: () {
                    HapticUtils.selectionClick();
                    setState(() {
                      _historyShown = math.min(
                        _historyShown + _historyStep * 4,
                        _earlier.length,
                      );
                    });
                  },
                  child: const Text('Show earlier doses'),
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
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: colors.error,
              minimumSize: const Size(96, AppSpace.control),
            ),
            onPressed: () => _delete(entry.name),
            icon: const Icon(AppIcons.delete),
            label: const Text('Delete medication'),
          ),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final DoseRecord record;

  const _HistoryRow(this.record);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final taken = record.taken;
    final at = record.takenAt;

    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          children: [
            Text(
              '${dayLabel(record.scheduledAt, DateTime.now())}, '
              '${clockTime(context, record.scheduledAt)}',
              style: textTheme.bodyLarge,
            ),
            Text(
              !taken
                  ? 'Skipped'
                  : at == null
                  ? 'Taken'
                  : 'Taken at ${clockTime(context, at)}',
              style: textTheme.bodyLarge?.copyWith(
                color: taken ? colors.medication : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
