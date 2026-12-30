import 'package:flutter/material.dart';

import '../home/dose_receipt_row.dart';
import '../home/dose_recorder.dart';
import '../home/dose_sheet.dart';
import '../home/dose_week_chart.dart';
import '../home/home_clock.dart';
import '../home/next_step_hero.dart';
import '../home/quick_actions.dart';
import '../home/symptom_trend_card.dart';
import '../home/today_timeline.dart';
import '../home/week_practice_card.dart';
import '../Manage/saved_symptom.dart' show splitSymptom;
import '../services/care_focus.dart';
import '../services/record_rows.dart';
import '../services/symptom_trend.dart';
import '../services/today_plan.dart';
import '../settings/left_behind_notice.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/log_timestamp.dart';
import '../widgets/app_page.dart';
import '../widgets/empty_state.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/reveal.dart';
import '../widgets/updates_while_shown.dart';

/// Home shows what needs a record now, the quick actions, the day, the week, and
/// trends.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.nextStepKey,
    this.logSymptomKey,
    this.motionCoachKey,
    @visibleForTesting this.readClock = DateTime.now,
  });

  /// Tutorial targets.
  final GlobalKey? nextStepKey;
  final GlobalKey? logSymptomKey;
  final GlobalKey? motionCoachKey;

  final DateTime Function() readClock;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// Everything Home shows, read from the records once for each change of the
/// health data and each new day.
class _HomeData {
  final int version;
  final TodayPlan plan;
  final List<SymptomEntry> symptoms;

  /// What the records say about one symptom beside doses or practice, or that
  /// there are too few of them. Null when there is nothing to compare.
  final String? comparison;

  /// Whether [comparison] compares something.
  final bool hasComparison;

  _HomeData._(
    this.version,
    this.plan,
    this.symptoms,
    this.comparison,
    this.hasComparison,
  );

  factory _HomeData.read(Singleton store, DateTime now) {
    final insights = store.longitudinalInsights;
    return _HomeData._(
      store.healthDataVersion,
      TodayPlan.build(
        schedule: store.schedule,
        scheduleIds: store.scheduleIDs,
        medicationEvents: store.medicationEvents,
        log: store.log,
        recoverySessions: store.recoverySessions,
        movementGoal: store.weeklyPhysicalExerciseGoal,
        speechGoal: store.weeklySpeechExerciseGoal,
        focus: CareFocusStore.shared.selected,
        now: now,
      ),
      // The note after a symptom name would make each entry a symptom of its
      // own in the counts.
      SymptomEntry.parse([
        for (final SymptomRow row in store.log.map(SymptomRow.new))
          row.length < 2
              ? row
              : SymptomRow.of(
                  time: row.time,
                  symptom: splitSymptom(row.symptom).symptom ?? row.symptom,
                  severity: row.severity,
                ),
      ]),
      insights.summary,
      insights.hasMeaningfulData,
    );
  }
}

class _HomeScreenState extends State<HomeScreen> with UpdatesWhileShown {
  final Singleton _store = Singleton();
  final DoseRecorder _recorder = DoseRecorder();
  late final HomeClock _clock = HomeClock(widget.readClock);
  late _HomeData _data = _HomeData.read(_store, _clock.now());
  late String _phaseKey = _data.plan.phaseKeyAt(_clock.now());

  @override
  void initState() {
    super.initState();
    _store.addListener(_onRecords);
    _recorder.addListener(_onRecords);
    CareFocusStore.shared.addListener(updateWhenShown);
    _clock.addListener(_onMinute);
  }

  @override
  void dispose() {
    _store.removeListener(_onRecords);
    _recorder.dispose();
    CareFocusStore.shared.removeListener(updateWhenShown);
    _clock.dispose();
    super.dispose();
  }

  /// The singleton notifies for many reasons. Only a new version of the
  /// health data changes Home.
  void _onRecords() {
    if (_recorder.isSaving) return;
    if (_store.healthDataVersion != _data.version) updateWhenShown();
  }

  void _onMinute() {
    final now = _clock.value;
    _recorder.expire(now);
    if (!DateUtils.isSameDay(now, _data.plan.day)) {
      updateWhenShown();
    } else if (_data.plan.phaseKeyAt(now) != _phaseKey) {
      setState(() => _phaseKey = _data.plan.phaseKeyAt(now));
    }
  }

  @override
  void applyUpdate() {
    final now = _clock.now();
    _data = _HomeData.read(_store, now);
    _phaseKey = _data.plan.phaseKeyAt(now);
  }

  Future<void> _answer(
    List<PlannedDose> doses,
    DoseMark mark, {
    DateTime? takenAt,
  }) async {
    if (_recorder.isSaving) return;
    final report = await _recorder.save(
      doses,
      mark,
      now: _clock.now(),
      takenAt: takenAt,
    );
    if (report == null || !mounted) return;
    if (!report.isComplete) {
      // The row under the card names the doses that were saved.
      showDoseRefusal(context, report);
    } else if (mark == DoseMark.taken) {
      HapticUtils.success();
    } else {
      HapticUtils.mediumImpact();
    }
  }

  void _take(List<PlannedDose> doses) => _answer(doses, DoseMark.taken);

  Future<void> _undo() async {
    final report = await _recorder.undoLast();
    if (report == null || !mounted) return;
    report.isComplete
        ? HapticUtils.mediumImpact()
        : showDoseRefusal(context, report);
  }

  Future<void> _openDoses(List<PlannedDose> doses) async {
    final answer = await showDoseSheet(
      context,
      doses,
      now: _clock.now(),
      onOpenMedications: _openMedications,
    );
    if (answer == null || !mounted) return;
    await _answer(answer.doses, answer.mark, takenAt: answer.takenAt);
  }

  void _openMedications() => Navigator.pushNamed(context, '/scheduleScreen');

  void _openSymptoms() {
    HapticUtils.lightImpact();
    Navigator.pushNamed(context, '/logScreen');
  }

  void _openPractice() {
    HapticUtils.selectionClick();
    _store.setPage(2);
  }

  late final HomeActions _actions = HomeActions(
    addMedication: () => Navigator.pushNamed(context, '/editScheduleScreen'),
    logSymptom: () => openSymptomForm(context),
    openMovement: () => Navigator.pushNamed(context, '/exerciseScreen'),
    openSpeech: () => Navigator.pushNamed(context, '/speechScreen'),
  );

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context);
    final plan = _data.plan;
    final now = _clock.now();
    final step = plan.nextStepAt(now);
    final trends = _trends(plan, now);

    return PageScroll.slivers(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        SliverPadding(
          padding: padding.copyWith(bottom: AppSpace.section),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LeftBehindNotice(),
                Reveal(
                  child: Column(
                    children: [
                      NextStepHero(
                        key: widget.nextStepKey,
                        step: step,
                        clock: _clock,
                        recorder: _recorder,
                        onAddMedication: _actions.addMedication,
                        onTake: _take,
                        onMore: _openDoses,
                      ),
                      DoseReceiptRow(recorder: _recorder, onUndo: _undo),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.s4),
                QuickActions(
                  actions: _actions,
                  step: step,
                  logSymptomKey: widget.logSymptomKey,
                  motionCoachKey: widget.motionCoachKey,
                ),
                const SizedBox(height: AppSpace.section),
                Reveal(
                  delay: const Duration(milliseconds: 90),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionHeading(
                        title:
                            '${weekdayNames[plan.day.weekday - 1]}, '
                            '${logMonthNames[plan.day.month - 1]} '
                            '${plan.day.day}',
                      ),
                      const SizedBox(height: AppSpace.s1),
                      TodayTimeline(
                        plan: plan,
                        now: now,
                        leading: {
                          if (step is TakeDoseStep)
                            for (final dose in step.doses) dose.key,
                        },
                        onTake: (dose) => _take([dose]),
                        onOpenDose: (dose) => _openDoses([dose]),
                        onOpenSymptoms: _openSymptoms,
                        onOpenPractice: _openPractice,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.section),
                const SectionHeading(title: "This week's practice"),
                const SizedBox(height: AppSpace.heading),
                WeekPracticeCard(
                  movement: plan.movement,
                  speech: plan.speech,
                  onOpen: _openPractice,
                ),
              ],
            ),
          ),
        ),
        // Trends are far below the fold, so they are built on approach.
        SliverPadding(
          padding: padding.copyWith(top: 0),
          sliver: SliverList.builder(
            itemCount: trends.length,
            itemBuilder: (context, index) => trends[index],
          ),
        ),
      ],
    );
  }

  List<Widget> _trends(TodayPlan plan, DateTime now) {
    final textTheme = Theme.of(context).textTheme;
    final hasSymptoms = _data.symptoms.isNotEmpty;
    final comparison = hasSymptoms ? _data.comparison : null;

    return [
      if (!hasSymptoms)
        const EmptyState(
          title: 'No symptom entries yet',
          body: 'Log symptoms over time to view your history and trends.',
        )
      else ...[
        const SectionHeading(title: 'Symptom trends'),
        const SizedBox(height: AppSpace.heading),
        SymptomTrendCard(
          entries: _data.symptoms,
          now: now,
          onOpenLog: _openSymptoms,
        ),
      ],
      if (comparison != null)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.tight),
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(comparison, style: textTheme.bodyLarge),
                if (_data.hasComparison) ...[
                  const SizedBox(height: AppSpace.s1),
                  Text(
                    'A comparison does not show what causes a symptom.',
                    style: textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
      if (plan.hasMedications)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.section),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeading(title: "This week's doses"),
              const SizedBox(height: AppSpace.s2),
              DoseWeekChart(
                days: plan.doseWeek,
                now: now,
                onOpen: _openMedications,
              ),
            ],
          ),
        ),
    ];
  }
}
