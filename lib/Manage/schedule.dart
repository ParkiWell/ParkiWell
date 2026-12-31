import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark;
import '../home/dose_words.dart';
import '../home/drawn_check.dart';
import '../services/today_plan.dart';
import '../settings/reminder_state.dart' show RemindersRow;
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/app_feedback.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/empty_state.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/page_scroll.dart' show bringClearOfMessage;
import '../widgets/updates_while_shown.dart';
import 'dose_day_listener.dart';
import 'dose_history_screen.dart';
import 'editSchedule.dart';
import 'health_records.dart';
import 'medication_day.dart';
import 'medication_detail_screen.dart';
import 'medication_name.dart';
import 'record_doses.dart';

/// Every saved medication with its schedule and its next dose, and below them the
/// inactive ones.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key, this.addedId});

  /// The medication that was just added. The page opens with it in view.
  final String? addedId;

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen>
    with UpdatesWhileShown, HealthRecordsListener, DoseDayListener {
  List<_Medication> _due = const [];
  List<_Medication> _later = const [];
  List<MedicationEntry> _stopped = const [];

  /// See [repeatedNames].
  List<String> _repeated = const [];

  bool _hasRecords = false;

  late String? _addedId = widget.addedId;
  final GlobalKey _added = GlobalKey();

  Key _keyOf(String id) => id == _addedId ? _added : ValueKey(id);

  @override
  void initState() {
    super.initState();
    if (_addedId != null) bringClearOfMessage(() => _added.currentContext);
  }

  Future<void> _add() async {
    final id = await Navigator.of(context).push(
      MaterialPageRoute<String>(
        builder: (_) => const EditScheduleScreen(isAboveList: true),
      ),
    );
    if (id == null || !mounted) return;
    setState(() => _addedId = id);
    bringClearOfMessage(() => _added.currentContext);
  }

  bool get _isEmpty => _due.isEmpty && _later.isEmpty && _stopped.isEmpty;

  @override
  void readRecords() {
    readDoses();
    _hasRecords = singleton.doses.all.isNotEmpty;
    final now = DateTime.now();
    final entries = MedicationEntry.readAll(singleton);
    _repeated = repeatedNames(entries);
    _stopped = [
      for (final entry in entries)
        if (entry.isStopped) entry,
    ]..sort((a, b) => b.endsAt!.compareTo(a.endsAt!));
    final all = [
      for (final entry in entries.where((entry) => !entry.isStopped))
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
          lastTaken: entry.isAsNeeded ? lastTaken(singleton, entry.id) : null,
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

  void _openMedication(MedicationEntry entry) {
    HapticUtils.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MedicationDetailScreen(scheduleId: entry.id),
      ),
    );
  }

  Future<void> _restart(MedicationEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    final isDone = await singleton.restartMedication(entry.id);
    if (!messenger.mounted) return;
    isDone ? HapticUtils.mediumImpact() : HapticUtils.error();
    showAppMessageOn(
      messenger,
      isDone
          ? 'Tracking resumed for ${entry.name}'
          : "Couldn't resume tracking. Try again.",
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Medications',
      dock: ModernButton(
        text: _due.isEmpty && _later.isEmpty
            ? 'Add a medication'
            : 'Add another medication',
        icon: AppIcons.add,
        prefersOneLine: true,
        onPressed: _add,
      ),
      // AppPage reports the extent of its bars through MediaQuery, so the
      // padding needs a context below the page.
      body: Builder(
        builder: (context) => _isEmpty
            ? PageScroll(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const EmptyState(
                      title: 'No medications yet',
                      body:
                          'Add your medications to start tracking your daily '
                          'doses.',
                    ),
                    // Records stay after the last medication was deleted.
                    if (_hasRecords) ...[
                      const SizedBox(height: AppSpace.s4),
                      CanvasRow(title: 'Dose history', onTap: _openHistory),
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
    final repeatedNote = Text(
      '${joinWords(_repeated)} ${_repeated.length == 1 ? 'is' : 'are'} listed '
      'more than once. Check that each schedule is right.',
      style: Theme.of(context).textTheme.bodyLarge,
    );
    // With large text the note would push the doses out of the first view.
    final noteLast = usesLargeText(context) && _due.isNotEmpty;
    return PageScroll.slivers(
      slivers: [
        SliverPadding(
          padding: padding,
          sliver: SliverMainAxisGroup(
            slivers: [
              if (_repeated.isNotEmpty && !noteLast)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.s6),
                    child: repeatedNote,
                  ),
                ),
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
                      key: _keyOf(item.entry.id),
                      item: item,
                      onOpen: () => _openMedication(item.entry),
                      onTaken: () => recordDoses(context, recorder, [
                        item.next!.doses.first,
                      ], DoseMark.taken),
                    );
                  },
                ),
                if (_repeated.isNotEmpty && noteLast)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpace.s6),
                      child: repeatedNote,
                    ),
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
                  key: _keyOf(_later[index].entry.id),
                  item: _later[index],
                  onOpen: () => _openMedication(_later[index].entry),
                ),
              ),
              if (_due.isNotEmpty || _later.isNotEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: AppSpace.s6),
                    child: GroupedSection(children: [RemindersRow()]),
                  ),
                ),
              if (_stopped.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: _due.isEmpty && _later.isEmpty
                          ? 0
                          : AppSpace.section,
                    ),
                    child: const SectionHeading(title: 'Inactive medications'),
                  ),
                ),
                SliverList.separated(
                  itemCount: _stopped.length,
                  separatorBuilder: (context, _) =>
                      Divider(height: 1, color: context.colors.divider),
                  itemBuilder: (context, index) => _StoppedRow(
                    key: ValueKey(_stopped[index].id),
                    entry: _stopped[index],
                    onOpen: () => _openMedication(_stopped[index]),
                    onRestart: () => _restart(_stopped[index]),
                  ),
                ),
              ],
              if (_hasRecords)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpace.s6),
                    child: CanvasRow(
                      title: 'Dose history',
                      onTap: _openHistory,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A medication that is not in use. It opens like the others, and one button
/// brings it back.
class _StoppedRow extends StatelessWidget {
  final MedicationEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onRestart;

  const _StoppedRow({
    super.key,
    required this.entry,
    required this.onOpen,
    required this.onRestart,
  });

  @override
  Widget build(BuildContext context) => AdaptiveRow(
    stackedGap: 0,
    trailing: Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
      child: OutlinedButton(
        onPressed: onRestart,
        child: Text(
          'Resume tracking',
          semanticsLabel: 'Resume tracking ${entry.name}',
          textScaler: buttonTextScaler(context),
        ),
      ),
    ),
    child: CanvasRow(
      title: entry.name,
      subtitle: stoppedLabel(entry.endsAt!, DateTime.now()),
      chevron: false,
      onTap: onOpen,
    ),
  );
}

/// A medication with its doses of today.
class _Medication {
  final MedicationEntry entry;
  final MedicationDay today;
  final DoseMoment? next;

  /// The first dose after today.
  final LaterDose? later;

  /// Only for a medication that is taken as needed.
  final DateTime? lastTaken;

  _Medication(
    this.entry,
    this.today,
    DateTime now, {
    required this.later,
    required this.lastTaken,
  }) : next = doseMomentOf(today.doses, now);

  /// Whether every dose of today has a record and the last one was taken.
  bool get endedTaken =>
      next == null && today.isRecorded && today.doses.last.isTaken;

  bool get isDue => next?.isWaiting ?? false;

  /// "Today's 8:00 PM dose skipped". The other doses of the day can have been
  /// taken, so the words name this one.
  static String _skipped(BuildContext context, PlannedDose dose, DateTime now) {
    final slot = dose.slot;
    return [
      // The late doses of the evening before are listed shortly after midnight.
      DateUtils.isSameDay(dose.day, now) ? "Today's" : "Yesterday's",
      if (slot != null) clockTime(context, slot),
      'dose skipped',
    ].join(' ');
  }

  /// The dose to act on, or what happened last and what follows.
  List<String> describeNext(BuildContext context) {
    final now = DateTime.now();
    final moment = next;
    if (moment != null) {
      final slot = moment.slot;
      return switch (moment.phase) {
        DosePhase.later => ['Next dose today at ${clockTime(context, slot!)}'],
        DosePhase.due => [doseTiming(context, slot, now)],
        _ => [doseTiming(context, slot, now), 'Not recorded yet'],
      };
    }
    if (entry.isAsNeeded) {
      final last = lastTaken;
      return [
        if (last != null)
          'Last taken ${relativeDay(last, now)} at ${clockTime(context, last)}',
      ];
    }
    final following = later;
    return [
      if (today.isRecorded)
        today.doses.last.isSkipped
            ? _skipped(context, today.doses.last, now)
            : doseStatus(context, today.doses.last, now),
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

    return Semantics(
      container: true,
      button: true,
      child: SurfaceCard(
        onTap: onOpen,
        padding: const EdgeInsets.all(AppSpace.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: MedicationName(
                    item.entry.name,
                    style: textTheme.titleLarge,
                  ),
                ),
                const RowChevron(),
              ],
            ),
            const SizedBox(height: AppSpace.s1),
            FactsLine.lines(item.describeNext(context)),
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
                      semanticLabel: markAsTakenFor(
                        context,
                        item.entry.name,
                        item.next?.slot,
                      ),
                      prefersOneLine: true,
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
                    MedicationName(
                      item.entry.name,
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpace.s1),
                    Text(
                      describeSchedule(context, item.entry),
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
