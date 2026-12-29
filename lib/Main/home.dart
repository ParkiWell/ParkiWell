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
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../services/care_focus.dart';
import '../services/symptom_trend.dart';
import '../services/today_plan.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/log_timestamp.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/motion_coach_entry.dart';
import '../widgets/reveal.dart';

/// Home answers "what is next": one hero, then the day, two quick actions,
/// the week, and trends.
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

  /// The pattern found across all records. Null until there is enough data.
  final String? pattern;
  final int patternEvents;

  _HomeData._(
    this.version,
    this.plan,
    this.symptoms,
    this.pattern,
    this.patternEvents,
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
      SymptomEntry.parse(store.log),
      insights.hasMeaningfulData ? insights.summary : null,
      insights.eventCount,
    );
  }
}

class _HomeScreenState extends State<HomeScreen> {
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
    CareFocusStore.shared.addListener(_reload);
    _clock.addListener(_onMinute);
  }

  @override
  void dispose() {
    _store.removeListener(_onRecords);
    _recorder.dispose();
    CareFocusStore.shared.removeListener(_reload);
    _clock.dispose();
    super.dispose();
  }

  /// The singleton notifies for many reasons. Only a new version of the
  /// health data changes Home.
  void _onRecords() {
    if (_recorder.isSaving) return;
    if (_store.healthDataVersion != _data.version) _reload();
  }

  void _onMinute() {
    final now = _clock.value;
    _recorder.expire(now);
    if (!DateUtils.isSameDay(now, _data.plan.day)) {
      _reload();
    } else if (_data.plan.phaseKeyAt(now) != _phaseKey) {
      setState(() => _phaseKey = _data.plan.phaseKeyAt(now));
    }
  }

  void _reload() {
    if (!mounted) return;
    final now = _clock.now();
    setState(() {
      _data = _HomeData.read(_store, now);
      _phaseKey = _data.plan.phaseKeyAt(now);
    });
  }

  Future<void> _answer(
    List<PlannedDose> doses,
    DoseMark mark, {
    DateTime? takenAt,
  }) async {
    if (_recorder.isSaving) return;
    final saved = await _recorder.record(
      doses,
      mark,
      now: _clock.now(),
      takenAt: takenAt,
    );
    if (!mounted) return;
    if (!saved) {
      showDoseNotSaved(context);
    } else if (mark == DoseMark.taken) {
      HapticUtils.success();
    } else {
      HapticUtils.mediumImpact();
    }
  }

  void _take(List<PlannedDose> doses) => _answer(doses, DoseMark.taken);

  Future<void> _undo() async {
    final saved = await _recorder.undo(now: _clock.now());
    if (!mounted) return;
    saved ? HapticUtils.mediumImpact() : showDoseNotSaved(context);
  }

  Future<void> _openDoses(List<PlannedDose> doses) async {
    final answer = await showDoseSheet(
      context,
      doses,
      now: _clock.now(),
      onOpenMedications: _openMedications,
    );
    if (answer == null || !mounted) return;
    await _answer(
      // One more dose is a new record, so it leaves the old one behind.
      answer.another
          ? [
              for (final dose in doses)
                PlannedDose(
                  scheduleId: dose.scheduleId,
                  name: dose.name,
                  details: dose.details,
                ),
            ]
          : doses,
      answer.mark,
      takenAt: answer.takenAt,
    );
  }

  void _openMedications() => Navigator.pushNamed(context, '/scheduleScreen');

  void _openSymptoms() {
    HapticUtils.lightImpact();
    Navigator.pushNamed(context, '/logScreen');
  }

  /// Practice belongs to the Recovery tab.
  void _openRecovery() {
    HapticUtils.selectionClick();
    _store.setPage(2);
  }

  late final HomeActions _actions = HomeActions(
    addMedication: () => Navigator.pushNamed(context, '/editScheduleScreen'),
    logSymptom: () => openSymptomForm(context),
    openMovement: () => motionCoachAvailable
        ? openMotionCoach(context)
        : Navigator.pushNamed(context, '/exerciseScreen'),
    openSpeech: () => Navigator.pushNamed(context, '/speechScreen'),
  );

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context);
    final plan = _data.plan;
    final now = _clock.now();
    final trends = _trends(plan, now);

    return CustomScrollView(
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
                Reveal(
                  child: Column(
                    children: [
                      NextStepHero(
                        key: widget.nextStepKey,
                        step: plan.nextStepAt(now),
                        clock: _clock,
                        recorder: _recorder,
                        actions: _actions,
                        onTake: _take,
                        onMore: _openDoses,
                      ),
                      DoseReceiptRow(recorder: _recorder, onUndo: _undo),
                    ],
                  ),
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
                      const SizedBox(height: 12),
                      TodayTimeline(
                        plan: plan,
                        now: now,
                        onTake: (dose) => _take([dose]),
                        onOpenDose: (dose) => _openDoses([dose]),
                        onOpenSymptoms: _openSymptoms,
                        onOpenPractice: _openRecovery,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                QuickActions(
                  onLogSymptom: _actions.logSymptom,
                  logSymptomKey: widget.logSymptomKey,
                  motionCoachKey: widget.motionCoachKey,
                ),
                const SizedBox(height: AppSpace.section + 8),
                const SectionHeading(title: 'Practice this week'),
                const SizedBox(height: 14),
                WeekPracticeCard(
                  movement: plan.movement,
                  speech: plan.speech,
                  onOpen: _openRecovery,
                ),
              ],
            ),
          ),
        ),
        // Trends are far below the fold, so they are built on approach.
        SliverPadding(
          padding: padding.copyWith(top: 8),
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
    final pattern = hasSymptoms ? _data.pattern : null;

    return [
      if (hasSymptoms)
        const Padding(
          padding: EdgeInsets.only(bottom: 14),
          child: SectionHeading(title: 'Your symptoms'),
        )
      else
        Text(
          'Once you log a symptom, its trend will appear here.',
          style: textTheme.bodyMedium,
        ),
      if (hasSymptoms)
        SymptomTrendCard(
          entries: _data.symptoms,
          now: now,
          onOpenLog: _openSymptoms,
        ),
      if (pattern != null)
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(pattern, style: textTheme.bodyLarge),
                const SizedBox(height: 4),
                Text(
                  'Found in ${_data.patternEvents} records. A pattern does '
                  'not explain a cause.',
                  style: textTheme.bodySmall?.copyWith(fontSize: 15),
                ),
              ],
            ),
          ),
        ),
      if (plan.hasMedications)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.section + 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeading(title: 'Your doses'),
              const SizedBox(height: 6),
              DoseWeekChart(
                days: plan.doseWeek,
                today: plan.day,
                onOpen: () {
                  HapticUtils.lightImpact();
                  _openMedications();
                },
              ),
            ],
          ),
        ),
    ];
  }
}
