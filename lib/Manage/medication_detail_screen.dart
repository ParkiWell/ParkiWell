import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark;
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/modern_button.dart';
import '../widgets/settle_touches.dart';
import '../widgets/status_card.dart';
import '../widgets/updates_while_shown.dart';
import 'confirm_delete.dart';
import 'dose_day_listener.dart';
import 'dose_days_chart.dart';
import 'dose_hero.dart';
import 'dose_history_screen.dart';
import 'dose_list.dart';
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

  /// See [DoseHero.isRecordedElsewhere].
  bool _isRecordedElsewhere = false;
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
    _isRecordedElsewhere =
        entry != null &&
        singleton.doses.hasRecordElsewhere(entry.id, today) &&
        day.doses.every((dose) => !dose.isOpen);
    _upNext = laterDose(
      schedule: singleton.schedule,
      scheduleIds: singleton.scheduleIDs,
      scheduleId: widget.scheduleId,
      now: now,
    );
    final history = doseHistory(singleton, widget.scheduleId);
    // Of two doses with one local time, which a trip can lead to, the second is
    // in addition to the dose of that time.
    final slots = <DateTime?>{};
    _earlier = [
      if (entry != null)
        for (final record
            in history
                .where((record) => record.scheduledAt.isBefore(today))
                .take(_earlierShown))
          PlannedDose(
            scheduleId: entry.id,
            name: record.name ?? entry.name,
            slot: slots.add(record.slot) ? record.slot : null,
            record: record,
          ),
    ];
    final week = doseDays(
      schedule: singleton.schedule,
      scheduleIds: singleton.scheduleIDs,
      doses: singleton.doses,
      scheduleId: widget.scheduleId,
      first: DateTime(today.year, today.month, today.day - 6),
      count: 7,
      now: now,
    );
    // Before the first record, and long after the last one, a chart has nothing
    // to show.
    _week = history.isEmpty || week.every((day) => day.doses.isEmpty)
        ? const []
        : week;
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

  Future<void> _stop(String name) async {
    HapticUtils.lightImpact();
    final stops = await showChoiceDialog<bool>(
      context,
      title: 'Stop $name?',
      message:
          'Use this when you no longer take $name. ParkiWell will stop showing '
          'its doses and sending reminders. Your dose history stays, and you '
          'can start it again at any time.',
      primary: const DialogChoice('Stop medication', true),
    );
    if (stops != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final id = widget.scheduleId;
    await _change(
      messenger,
      singleton.stopMedication(id),
      done: '$name stopped',
      failed: "Couldn't stop the medication. Try again.",
      onUndo: () => _change(
        messenger,
        singleton.restartMedication(id),
        failed: "Couldn't undo. $name is still stopped.",
      ),
    );
  }

  Future<void> _restart(String name) async {
    HapticUtils.lightImpact();
    await _change(
      ScaffoldMessenger.of(context),
      singleton.restartMedication(widget.scheduleId),
      done: '$name started again',
      failed: "Couldn't start the medication again. Try again.",
    );
  }

  /// Says what became of a change to the medication, and stays on the page,
  /// which shows it. An undo can come after the page has closed.
  static Future<void> _change(
    ScaffoldMessengerState messenger,
    Future<bool> change, {
    required String failed,
    String? done,
    VoidCallback? onUndo,
  }) async {
    final isDone = await change;
    if (!messenger.mounted) return;
    isDone ? HapticUtils.mediumImpact() : HapticUtils.error();
    if (isDone && done == null) return;
    showAppMessageOn(
      messenger,
      isDone ? done! : failed,
      onUndo: isDone ? onUndo : null,
    );
  }

  Future<void> _delete(String name) async {
    HapticUtils.lightImpact();
    final confirmed = await confirmDelete(
      context,
      title: 'Delete $name?',
      message:
          'This deletes its schedule and reminders for good. Doses you '
          'recorded stay in your dose history, where you can still correct '
          'them.\n\nTo keep the schedule for later, stop the medication '
          'instead.',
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
      title: entry?.name ?? 'Medication',
      hasPageTitle: entry != null,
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
        !entry.isStopped &&
        !recorder.isSettling &&
        (!hasPlan || (entry.times.isEmpty && day.isComplete));
    // The card already shows a dose that needs a record now.
    final onCard = moment?.isWaiting ?? false
        ? moment!.doses
        : const <PlannedDose>[];
    final endsAt = entry.endsAt;
    final large = usesLargeText(context);
    // With large text the strength fills several lines, and the button of the
    // card has to be in the first view.
    final detailsLast = large && (onCard.isNotEmpty || entry.isStopped);
    final details = entry.details.isEmpty
        ? null
        : Text(entry.details, style: textTheme.bodyMedium);
    final others = [
      for (final dose in day.doses)
        if (!onCard.any((shown) => shown.key == dose.key)) dose,
    ];

    return PageScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageTitle(
            entry.name,
            style: large ? textTheme.titleLarge : textTheme.headlineMedium,
          ),
          if (details != null && !detailsLast) ...[
            const SizedBox(height: AppSpace.s1),
            details,
          ],
          SizedBox(height: large ? AppSpace.s3 : AppSpace.s6),
          if (endsAt != null)
            StatusCard(
              title: stoppedLabel(endsAt, DateTime.now()),
              leadsWithActions: true,
              lines: const [
                'It no longer has scheduled doses or reminders in ParkiWell.',
              ],
              actions: [
                ModernButton(
                  text: 'Start again',
                  isOutlined: true,
                  onPressed: () => _restart(entry.name),
                ),
              ],
            )
          else
            DoseHero(
              moment: moment,
              settled: settled,
              day: day,
              upNext: _upNext,
              showName: false,
              isRecordedElsewhere: _isRecordedElsewhere,
              onTaken: _markTaken,
              onMore: _askAbout,
            ),
          if (details != null && detailsLast) ...[
            const SizedBox(height: AppSpace.s4),
            details,
          ],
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
            DoseList(
              doses: others,
              showName: false,
              isSettling: recorder.isSettling,
              onTaken: (dose) => _markTaken([dose]),
              onOpen: (dose) => _askAbout([dose]),
            ),
          ],
          const SizedBox(height: AppSpace.section),
          const SectionHeading(title: 'Schedule'),
          const SizedBox(height: AppSpace.s2),
          Text(describeSchedule(context, entry), style: textTheme.bodyLarge),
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
                )
              else
                Divider(height: 1, color: context.colors.divider),
              DoseHistoryRow(
                dose,
                showsName: false,
                isAdditional: isAdditionalDose(
                  dose,
                  _earlier.where(
                    (other) => DateUtils.isSameDay(
                      other.record!.scheduledAt,
                      dose.record!.scheduledAt,
                    ),
                  ),
                ),
                onOpen: () => askAboutDoses(context, recorder, [dose]),
              ),
            ],
            CanvasRow(title: 'Dose history', onTap: _openHistory),
          ],
          const SizedBox(height: AppSpace.section),
          // The buttons move up when the medication is stopped, and the last one
          // deletes it.
          SettleTouches(
            trigger: entry.isStopped,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ModernButton(
                  text: 'Edit medication',
                  icon: AppIcons.edit,
                  isOutlined: true,
                  onPressed: _edit,
                ),
                if (!entry.isStopped) ...[
                  const SizedBox(height: AppSpace.s3),
                  ModernButton(
                    text: 'Stop this medication',
                    isOutlined: true,
                    onPressed: () => _stop(entry.name),
                  ),
                ],
                const SizedBox(height: AppSpace.s6),
                TextActionButton(
                  text: 'Delete medication',
                  icon: AppIcons.delete,
                  isDestructive: true,
                  onPressed: () => _delete(entry.name),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
