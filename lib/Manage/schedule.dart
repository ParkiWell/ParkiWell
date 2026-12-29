import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark;
import '../home/drawn_check.dart';
import '../services/today_plan.dart';
import '../services/tutorial_targets.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'dose_day_listener.dart';
import 'dose_thread.dart';
import 'health_records.dart';
import 'medication_day.dart';
import 'medication_detail_screen.dart';
import 'settling_recorder.dart';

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

  bool get _isEmpty => _due.isEmpty && _later.isEmpty;

  @override
  void readRecords() {
    readDoses();
    final now = DateTime.now();
    final all = [
      for (final entry in MedicationEntry.readAll(singleton))
        _Medication(entry, MedicationDay(day.forSchedule(entry.id)), now),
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
          text: _isEmpty ? 'Add your first medication' : 'Add a medication',
          icon: AppIcons.add,
          // The list stays under the form, so finishing returns here.
          onPressed: () =>
              Navigator.of(context).pushNamed('/editScheduleScreen'),
        ),
      ),
      // AppPage reports the extent of its bars through MediaQuery, so the
      // padding needs a context below the page.
      body: Builder(
        builder: (context) =>
            _isEmpty ? const _EmptyMedications() : _buildList(context),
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
                    padding: EdgeInsets.only(bottom: 14),
                    child: SectionHeading(title: 'Due now'),
                  ),
                ),
                SliverList.separated(
                  itemCount: _due.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 14),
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
                      child: SectionHeading(title: 'Later'),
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
            ],
          ),
        ),
      ],
    );
  }
}

/// A medication with its doses of today.
class _Medication {
  final MedicationEntry entry;
  final MedicationDay today;
  final DoseMoment? next;

  _Medication(this.entry, this.today, DateTime now)
    : next = today.nextMoment(now);

  bool get isDue => next != null && next!.phase != DosePhase.later;

  String describeSchedule(BuildContext context) => describeDaysAndTimes(
    context,
    weekdays: entry.weekdays,
    times: entry.times,
    daysText: entry.daysText,
  );

  /// The dose to act on, or what happened last and what follows.
  String describeNext(BuildContext context) {
    final moment = next;
    if (moment != null) {
      final time = doseTimeLabel(context, moment.doses.first);
      return switch (moment.phase) {
        DosePhase.anytime => 'Any time today',
        DosePhase.overdue => '$time, not recorded',
        DosePhase.due => time,
        _ => 'Next dose today at $time',
      };
    }
    final following = NextDose.after([
      entry,
    ], DateTime.now())?.describe(context);
    if (today.isComplete) {
      final last = doseStatusLabel(context, today.doses.last);
      return [?last, ?following].join('\n');
    }
    return following ?? 'No day set';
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
    final large = MediaQuery.textScalerOf(context).scale(10) > 14;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(item.entry.name, style: textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          item.describeNext(context),
          style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
    final Widget action = item.isDue
        ? ModernButton(
            text: 'Taken',
            icon: AppIcons.check,
            // The dock holds the one filled button of this page.
            isOutlined: true,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            onPressed: onTaken,
          )
        : Padding(
            padding: const EdgeInsets.all(8),
            child: DrawnCheck(
              size: 40,
              fill: colors.medication,
              mark: colors.textOnPrimary,
              animate: true,
            ),
          );

    return GlassSurface(
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(22, 20, 18, 20),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                text,
                const SizedBox(height: 14),
                Align(alignment: Alignment.centerLeft, child: action),
              ],
            )
          : Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: 14),
                action,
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
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(AppRadius.control),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.entry.name, style: textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      item.describeSchedule(context),
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.describeNext(context),
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.medication,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(AppIcons.forward, size: 18, color: colors.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyMedications extends StatelessWidget {
  const _EmptyMedications();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    PlannedDose example(int hour, {bool taken = false}) {
      final slot = DateTime(now.year, now.month, now.day + 1, hour);
      return PlannedDose(
        scheduleId: 'example',
        name: '',
        details: 'With a glass of water',
        slot: slot,
        record: taken ? DoseRecord(taken: true, scheduledAt: slot) : null,
      );
    }

    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: pagePadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: box.maxHeight * 0.06),
            // A picture of a filled day, so it is not read out or tapped.
            ExcludeSemantics(
              child: IgnorePointer(
                child: DoseThread(
                  showName: false,
                  doses: [
                    example(8, taken: true),
                    example(13, taken: true),
                    example(18),
                  ],
                  onTaken: (_) {},
                  onOpen: (_) {},
                ),
              ),
            ),
            const SizedBox(height: 32),
            Semantics(
              header: true,
              child: Text(
                'Your day, dose by dose',
                style: textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Add a medication with its days and times. Then mark each dose '
              'as you take it.',
              style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
