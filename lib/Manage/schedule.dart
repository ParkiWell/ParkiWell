import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark;
import '../home/dose_words.dart';
import '../home/drawn_check.dart';
import '../services/today_plan.dart';
import '../services/tutorial_targets.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart' show RowChevron;
import '../widgets/empty_state.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'dose_day_listener.dart';
import 'dose_history_screen.dart';
import 'health_records.dart';
import 'medication_day.dart';
import 'medication_detail_screen.dart';
import 'record_doses.dart';

/// Every saved medication with its schedule and its next dose.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen>
    with HealthRecordsListener, DoseDayListener {
  List<_Medication> _due = const [];
  List<_Medication> _later = const [];

  bool _hasRecords = false;

  bool get _isEmpty => _due.isEmpty && _later.isEmpty;

  @override
  void readRecords() {
    readDoses();
    _hasRecords = singleton.doses.all.isNotEmpty;
    final now = DateTime.now();
    final all = [
      for (final entry in MedicationEntry.readAll(singleton))
        _Medication(
          entry,
          MedicationDay(day.forSchedule(entry.id)),
          now,
          later: laterDose(
            schedule: singleton.schedule,
            scheduleIds: singleton.scheduleIDs,
            scheduleId: entry.id,
            now: now,
          ),
        ),
    ];
    // A medication that was just marked keeps its place until the check has
    // drawn, so no other button moves under the finger.
    final held = recorder.isSettling
        ? {for (final item in _due) item.entry.id}
        : const <String>{};
    bool isDue(_Medication item) => item.isDue || held.contains(item.entry.id);
    _due = all.where(isDue).toList();
    _later = all.where((item) => !isDue(item)).toList();
  }

  void _openHistory() {
    HapticUtils.lightImpact();
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const DoseHistoryScreen()));
  }

  void _openMedication(_Medication item) {
    HapticUtils.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MedicationDetailScreen(scheduleId: item.entry.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Medications',
      dock: KeyedSubtree(
        key: TutorialTargets.scheduleAddMedicationKey,
        child: ModernButton(
          text: 'Add a medication',
          icon: AppIcons.add,
          // The list stays under the form, so finishing returns here.
          onPressed: () =>
              Navigator.of(context).pushNamed('/editScheduleScreen'),
        ),
      ),
      // AppPage reports the extent of its bars through MediaQuery, so the
      // padding needs a context below the page.
      body: Builder(
        builder: (context) => _isEmpty
            ? SingleChildScrollView(
                padding: pagePadding(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const EmptyState(
                      title: 'No medications added',
                      body:
                          'Add a medication to view its schedule and keep '
                          'track of your doses.',
                    ),
                    // Records stay after the last medication was deleted.
                    if (_hasRecords) ...[
                      const SizedBox(height: AppSpace.s4),
                      _HistoryButton(onPressed: _openHistory),
                    ],
                  ],
                ),
              )
            : _buildList(context),
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final padding = pagePadding(context);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: padding,
          sliver: SliverMainAxisGroup(
            slivers: [
              if (_due.isNotEmpty) ...[
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: AppSpace.heading),
                    child: SectionHeading(title: 'Doses to record'),
                  ),
                ),
                SliverList.separated(
                  itemCount: _due.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpace.s3),
                  itemBuilder: (context, index) {
                    final item = _due[index];
                    return _DueCard(
                      key: ValueKey(item.entry.id),
                      item: item,
                      onOpen: () => _openMedication(item),
                      onTaken: () => recordDoses(context, recorder, [
                        item.next!.doses.first,
                      ], DoseMark.taken),
                    );
                  },
                ),
                if (_later.isNotEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: AppSpace.section),
                      child: SectionHeading(title: 'Other medications'),
                    ),
                  ),
              ],
              SliverList.separated(
                itemCount: _later.length,
                separatorBuilder: (context, _) =>
                    Divider(height: 1, color: context.colors.divider),
                itemBuilder: (context, index) => _LaterRow(
                  key: ValueKey(_later[index].entry.id),
                  item: _later[index],
                  onOpen: () => _openMedication(_later[index]),
                ),
              ),
              if (_hasRecords)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpace.s6),
                    child: _HistoryButton(onPressed: _openHistory),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HistoryButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _HistoryButton({required this.onPressed});

  @override
  Widget build(BuildContext context) => Center(
    child: TextActionButton(text: 'View dose history', onPressed: onPressed),
  );
}

/// A medication with its doses of today.
class _Medication {
  final MedicationEntry entry;
  final MedicationDay today;
  final DoseMoment? next;

  /// The first dose after today.
  final LaterDose? later;

  _Medication(this.entry, this.today, DateTime now, {required this.later})
    : next = doseMomentOf(today.doses, now);

  /// Whether today is complete and its last dose was taken.
  bool get endedTaken =>
      next == null && today.isComplete && today.doses.last.isTaken;

  bool get isDue => next != null && next!.phase != DosePhase.later;

  String describeSchedule(BuildContext context) => describeDaysAndTimes(
    context,
    weekdays: entry.weekdays,
    times: entry.times,
    daysText: entry.daysText,
  );

  /// The dose to act on, or what happened last and what follows.
  List<String> describeNext(BuildContext context) {
    final now = DateTime.now();
    final moment = next;
    if (moment != null) {
      final slot = moment.slot;
      return switch (moment.phase) {
        DosePhase.later => ['Next dose today at ${clockTime(context, slot!)}'],
        DosePhase.due => [scheduledLabel(context, slot, now)],
        _ => [scheduledLabel(context, slot, now), 'Not recorded'],
      };
    }
    final following = later;
    return [
      if (today.isComplete) doseStatus(context, today.doses.last, now),
      following == null
          ? 'No upcoming doses'
          : laterDoseLabel(context, following, now),
    ];
  }
}

/// A medication that can be marked now. Only these stand on a surface.
class _DueCard extends StatelessWidget {
  final _Medication item;
  final VoidCallback onOpen;
  final VoidCallback onTaken;

  const _DueCard({
    super.key,
    required this.item,
    required this.onOpen,
    required this.onTaken,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return GlassSurface(
      onTap: onOpen,
      padding: const EdgeInsets.all(AppSpace.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(item.entry.name, style: textTheme.titleLarge),
              ),
              const RowChevron(),
            ],
          ),
          const SizedBox(height: AppSpace.s1),
          MetadataLine(item.describeNext(context)),
          const SizedBox(height: AppSpace.s4),
          // The check takes the place of the button, so no other button moves
          // under the finger.
          Stack(
            alignment: Alignment.center,
            children: [
              Visibility(
                visible: item.isDue,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: SizedBox(
                  width: double.infinity,
                  child: ModernButton(
                    text: 'Mark as taken',
                    // The dock holds the one filled button of this page.
                    isOutlined: true,
                    onPressed: onTaken,
                  ),
                ),
              ),
              if (!item.isDue)
                DrawnCheck(
                  size: 44,
                  fill: colors.medication,
                  mark: colors.textOnPrimary,
                  animate: true,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A medication with nothing to mark now, as plain text on the canvas.
class _LaterRow extends StatelessWidget {
  final _Medication item;
  final VoidCallback onOpen;

  const _LaterRow({super.key, required this.item, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(AppRadius.control),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.s4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.entry.name, style: textTheme.titleMedium),
                    const SizedBox(height: AppSpace.s1),
                    Text(
                      item.describeSchedule(context),
                      style: textTheme.bodyMedium,
                    ),
                    for (final (index, line)
                        in item.describeNext(context).indexed) ...[
                      const SizedBox(height: 2),
                      Text(
                        line,
                        style: textTheme.bodyMedium?.copyWith(
                          // The color means taken on every medication screen.
                          color: index == 0 && item.endedTaken
                              ? context.colors.medication
                              : null,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.s3),
              const RowChevron(),
            ],
          ),
        ),
      ),
    );
  }
}
