import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark;
import '../services/today_plan.dart';
import '../settings/reminder_state.dart' show RemindersRow;
import '../singleton.dart';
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
import 'editSchedule.dart';
import 'health_records.dart';
import 'medication_day.dart';
import 'record_dose_sheet.dart';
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
  DateTime? _lastTaken;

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
    _lastTaken = lastTaken(singleton, widget.scheduleId);
    final history = doseHistory(singleton, widget.scheduleId);
    final earlierDays = {
      for (final record
          in history
              .where((record) => record.scheduledAt.isBefore(today))
              .take(_earlierShown))
        DateUtils.dateOnly(record.scheduledAt),
    };
    _earlier = [
      if (entry != null)
        for (final day in earlierDays)
          ...dosesOfMedication(
            schedule: singleton.schedule,
            scheduleIds: singleton.scheduleIDs,
            doses: singleton.doses,
            scheduleId: entry.id,
            day: day,
            now: now,
          ).reversed.where((dose) => !dose.isOpen),
    ].take(_earlierShown).toList();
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

  /// Records a dose of a medication that is taken as needed.
  void _recordNow(MedicationEntry entry) => recordDoses(context, recorder, [
    PlannedDose(scheduleId: entry.id, name: entry.name, details: entry.details),
  ], DoseMark.taken);

  void _openHistory([DateTime? day]) {
    HapticUtils.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            DoseHistoryScreen(scheduleId: widget.scheduleId, day: day),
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
      title: 'Stop tracking $name?',
      message:
          'ParkiWell will remove its upcoming doses and reminders. Your '
          'previous dose records will remain in your history. You can resume '
          'tracking at any time.',
      primary: const DialogChoice('Stop tracking', true),
    );
    if (stops != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final id = widget.scheduleId;
    final store = singleton;
    // It can be in use again or deleted by the time of an undo.
    bool isStopped() => MedicationEntry.find(store, id)?.isStopped ?? false;
    await _change(
      messenger,
      store.stopMedication(id),
      done: 'Tracking stopped for $name',
      failed: "Couldn't stop tracking. Try again.",
      onUndo: () {
        if (!isStopped()) return;
        _change(
          messenger,
          store.restartMedication(id),
          failed: "Couldn't undo. $name is still inactive.",
        );
      },
      canUndo: isStopped,
    );
  }

  Future<void> _restart(String name) async {
    HapticUtils.lightImpact();
    await _change(
      ScaffoldMessenger.of(context),
      singleton.restartMedication(widget.scheduleId),
      done: 'Tracking resumed for $name',
      failed: "Couldn't resume tracking. Try again.",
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
    bool Function()? canUndo,
  }) async {
    final isDone = await change;
    if (!messenger.mounted) return;
    isDone ? HapticUtils.mediumImpact() : HapticUtils.error();
    if (isDone && done == null) return;
    showAppMessageOn(
      messenger,
      isDone ? done! : failed,
      onUndo: isDone ? onUndo : null,
      records: canUndo == null ? null : Singleton(),
      canUndo: canUndo,
    );
  }

  Future<void> _delete(String name) async {
    HapticUtils.lightImpact();
    final confirmed = await confirmDelete(
      context,
      title: 'Delete $name?',
      message:
          'Its schedule and reminders will be permanently deleted. The doses '
          "you've recorded will stay in your history, where you can still "
          'review and edit them.\n\n'
          'If you might need the schedule again, stop tracking the medication '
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
                  'This medication has been deleted.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              )
            : _buildEntry(context, entry),
      ),
    );
  }

  Widget _buildEntry(BuildContext context, MedicationEntry entry) {
    final textTheme = Theme.of(context).textTheme;
    final onCard = dosesOnCard;
    final endsAt = entry.endsAt;
    final large = usesLargeText(context);

    return PageScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageTitle(
            entry.name,
            style: large ? textTheme.titleLarge : textTheme.headlineMedium,
          ),
          if (entry.details.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s1),
            Text(entry.details, style: textTheme.bodyMedium),
          ],
          SizedBox(height: large ? AppSpace.s3 : AppSpace.s6),
          if (endsAt != null)
            StatusCard(
              title: stoppedLabel(endsAt, DateTime.now()),
              leadsWithActions: true,
              lines: const [
                "ParkiWell isn't scheduling doses or sending reminders for this "
                    'medication.',
              ],
              actions: [
                ModernButton(
                  text: 'Resume tracking',
                  isOutlined: true,
                  onPressed: () => _restart(entry.name),
                ),
              ],
            )
          else if (entry.isAsNeeded)
            _AsNeededCard(
              lastTaken: _lastTaken,
              onTaken: () => _recordNow(entry),
            )
          else
            DoseHero(
              moment: moment,
              settled: settled,
              day: day,
              upNext: _upNext,
              showName: false,
              isRecordedElsewhere: _isRecordedElsewhere,
              isPartial: day.unlisted.contains(widget.scheduleId),
              onTaken: _markTaken,
              onMore: _askAbout,
            ),
          const SizedBox(height: AppSpace.s3),
          ModernButton(
            text: 'Record a dose',
            icon: AppIcons.add,
            isOutlined: true,
            onPressed: () =>
                recordAnyDose(context, recorder, scheduleId: entry.id),
          ),
          // The card says everything about a single dose.
          if (day.doses.any((dose) => !onCard.contains(dose.key))) ...[
            const SizedBox(height: AppSpace.section),
            const SectionHeading(title: "Today's doses"),
            const SizedBox(height: AppSpace.heading),
            DoseList(
              doses: day.doses,
              onCard: onCard,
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
          // Nothing reminds of the other medications.
          if (!entry.isStopped && !entry.isAsNeeded) ...[
            const SizedBox(height: AppSpace.s4),
            const GroupedSection(children: [RemindersRow()]),
          ],
          if (_week.isNotEmpty) ...[
            const SizedBox(height: AppSpace.section),
            const SectionHeading(title: 'Last 7 days'),
            const SizedBox(height: AppSpace.s2),
            DoseDaysChart(
              days: _week,
              now: DateTime.now(),
              onOpenDay: _openHistory,
              onOpenDays: _openHistory,
            ),
          ],
          if (_earlier.isNotEmpty) ...[
            const SizedBox(height: AppSpace.section),
            // Large text would put a page of doses before the buttons below. The
            // history has the same ones.
            if (!large) const SectionHeading(title: 'Recent doses'),
            for (final (index, dose)
                in large ? const <(int, PlannedDose)>[] : _earlier.indexed) ...[
              if (index == 0 || _earlier[index - 1].day != dose.day)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.s4),
                  // Each row reads its day aloud.
                  child: ExcludeSemantics(
                    child: Text(
                      shortDayLabel(dose.day, DateTime.now()),
                      style: textTheme.titleSmall,
                    ),
                  ),
                )
              else
                Divider(height: 1, color: context.colors.divider),
              DoseHistoryRow(
                dose,
                showsName: false,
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
                    text: 'Stop tracking',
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

/// A medication that is taken as needed: when it was taken last, and one tap for
/// a dose that was taken now.
class _AsNeededCard extends StatelessWidget {
  const _AsNeededCard({required this.lastTaken, required this.onTaken});

  final DateTime? lastTaken;
  final VoidCallback onTaken;

  @override
  Widget build(BuildContext context) {
    final last = lastTaken;
    final now = DateTime.now();
    return StatusCard(
      title: 'Taken as needed',
      isLive: true,
      lines: [
        last == null
            ? 'No doses recorded yet'
            : 'Last taken ${relativeDay(last, now)} at '
                  '${clockTime(context, last)}',
      ],
      actions: [
        ModernButton(
          text: 'Mark as taken now',
          icon: AppIcons.check,
          onPressed: onTaken,
        ),
      ],
    );
  }
}
