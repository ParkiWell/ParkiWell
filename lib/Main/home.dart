import 'dart:async';

import 'package:flutter/material.dart';

import '../Manage/medication_detail_screen.dart';
import '../Manage/symptom_moment.dart';
import '../Manage/symptom_shortcuts.dart';
import '../Recovery/open_guided_session.dart';
import '../Recovery/recovery_data.dart';
import '../home/dose_question.dart';
import '../home/dose_recorder.dart';
import '../home/dose_sheet.dart';
import '../home/first_steps.dart';
import '../home/home_clock.dart';
import '../home/home_notice.dart';
import '../home/keeps_height.dart';
import '../home/medication_card.dart';
import '../home/medication_rows.dart';
import '../home/quick_actions.dart';
import '../home/symptom_section.dart';
import '../home/today_timeline.dart';
import '../home/video_card.dart';
import '../home/week_rows.dart';
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_report_launcher.dart' show openStoredSession;
import '../motion_coach/motion_session_history.dart';
import '../profile/care_focus_view.dart';
import '../services/app_logger.dart';
import '../services/care_focus.dart';
import '../services/feature_flags.dart';
import '../services/home_layout.dart';
import '../services/practice_suggestion.dart';
import '../services/saved_symptom.dart';
import '../services/today_plan.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/motion_coach_entry.dart';
import '../widgets/reveal.dart';
import '../widgets/updates_while_shown.dart';
import '../widgets/weekly_goal.dart' show WeeklyGoalProgress;

/// Home: the medications, what the person put first, the other things to start,
/// the day, and the week.
///
/// The saved priorities alone decide which section stands where. What happens
/// during the day changes only what a section says, so a button stays where the
/// hand expects it.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    @visibleForTesting this.readClock = DateTime.now,
  });

  final DateTime Function() readClock;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// Everything Home shows, read from the records once for each change of the
/// health data and each new day.
class _HomeData {
  _HomeData._({
    required this.version,
    required this.plan,
    required this.symptomsThisWeek,
    required this.suggestion,
    required this.coach,
  });

  factory _HomeData.read(Singleton store, DateTime now) {
    final symptoms = store.readSymptoms();
    final plan = TodayPlan.build(
      schedule: store.schedule,
      scheduleIds: store.scheduleIDs,
      doses: store.doses,
      symptoms: symptoms,
      recoverySessions: store.recoverySessions,
      movementGoal: store.weeklyPhysicalExerciseGoal,
      speechGoal: store.weeklySpeechExerciseGoal,
      priorities: CareFocusStore.shared.priorities,
      now: now,
    );
    final monday = PracticeWeek.startOf(now);
    final nextMonday = DateTime(monday.year, monday.month, monday.day + 7);
    return _HomeData._(
      version: store.healthDataVersion,
      plan: plan,
      symptomsThisWeek: [
        for (final entry in symptoms)
          if (entry.at case final at?
              when !at.isBefore(monday) && at.isBefore(nextMonday))
            at,
      ],
      suggestion: practiceSuggestionOf(store),
      coach: coachPracticeOf(store.recoverySessions, now),
    );
  }

  final int version;
  final TodayPlan plan;
  final List<DateTime> symptomsThisWeek;

  /// The practice to lead with.
  final PracticeSuggestion? suggestion;
  final CoachPractice coach;

  /// The name of the last session of this kind today.
  String? doneToday({required bool isSpeech}) {
    final done =
        plan.practice.where((session) => session.isSpeech == isSpeech).toList()
          ..sort((a, b) => a.at.compareTo(b.at));
    return done.isEmpty ? null : HistoryEntry.of(done.last.record).title;
  }

  /// The symptoms that were logged last. The entries of the plan have a time,
  /// and the newest is the first.
  SymptomMoment? get latestSymptoms => groupByTime(plan.symptoms).firstOrNull;
}

class _HomeScreenState extends State<HomeScreen> with UpdatesWhileShown {
  final Singleton _store = Singleton();
  final DoseRecorder _recorder = DoseRecorder();
  late final HomeClock _clock = HomeClock(widget.readClock);
  late final AppLifecycleListener _lifecycle;
  late _HomeData _data = _HomeData.read(_store, _clock.now());
  late String _phaseKey;

  /// True after an answer about a dose, until the person leaves Home. Nothing
  /// gets shorter in that time, so nothing moves under the finger.
  bool _keepsHeight = false;

  /// Whether the last answer was given on the medication card, which then has
  /// the way back. The way back from an answer in the day is a message.
  bool _answeredOnCard = false;
  int _visit = 0;
  bool _isOpeningResult = false;

  @override
  void initState() {
    super.initState();
    _phaseKey = _data.plan.phaseKeyAt(_clock.now());
    _store.addListener(_onRecords);
    _recorder.addListener(_onRecords);
    CareFocusStore.shared.addListener(updateWhenShown);
    FeatureFlags.shared.addListener(updateWhenShown);
    _clock.addListener(_onMinute);
    _lifecycle = AppLifecycleListener(onHide: _leave);
  }

  @override
  void dispose() {
    _store.removeListener(_onRecords);
    _recorder.dispose();
    CareFocusStore.shared.removeListener(updateWhenShown);
    FeatureFlags.shared.removeListener(updateWhenShown);
    _clock.dispose();
    _lifecycle.dispose();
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
    _store.refreshWhileOpen();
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

  @override
  void onHidden() => _leave();

  /// Gives the page its usual heights again while nobody sees it.
  void _leave() {
    if (!_keepsHeight || !mounted) return;
    setState(() {
      _keepsHeight = false;
      _answeredOnCard = false;
      _visit += 1;
    });
  }

  Future<void> _answer(
    List<PlannedDose> doses,
    DoseMark mark, {
    required bool onCard,
    DateTime? takenAt,
  }) async {
    if (_recorder.isSettling) return;
    setState(() {
      _keepsHeight = true;
      _answeredOnCard = onCard;
    });
    final report = await saveDoses(
      context,
      _recorder,
      doses,
      mark,
      now: _clock.now(),
      takenAt: takenAt,
    );
    if (report == null || !mounted) return;
    if (!report.isComplete) {
      // The card or the day shows the doses that were saved.
      showDoseRefusal(context, report);
      return;
    }
    mark == DoseMark.taken ? HapticUtils.success() : HapticUtils.mediumImpact();
    if (!onCard && report.receipt != null) {
      final receipt = report.receipt!;
      showUndoMessage(
        ScaffoldMessenger.of(context),
        '${report.message(context)}.',
        receipt,
        // The doses of one answer come back to Home together.
        onUndo: () => unawaited(_undo(receipt)),
      );
    }
  }

  Future<void> _undo(DoseReceipt receipt) async {
    final report = await _recorder.undo(receipt);
    if (report == null || !mounted) return;
    report.isComplete
        ? HapticUtils.mediumImpact()
        : showDoseRefusal(context, report);
  }

  Future<void> _openDoses(
    List<PlannedDose> doses, {
    required bool onCard,
  }) async {
    if (_recorder.isSettling) return;
    final answer = await showDoseSheet(
      context,
      doses,
      now: _clock.now(),
      onOpenMedications: () => Navigator.pushNamed(context, '/scheduleScreen'),
    );
    if (answer == null || !mounted) return;
    await _answer(
      answer.doses,
      answer.mark,
      onCard: onCard,
      takenAt: answer.takenAt,
    );
  }

  void _open(String route) {
    HapticUtils.lightImpact();
    Navigator.pushNamed(context, route);
  }

  void _openTile(HomeTile tile) => switch (tile) {
    HomeTile.logSymptom => openSymptomForm(context),
    HomeTile.movementVideos => _open('/exerciseScreen'),
    HomeTile.speechVideos => _open('/speechScreen'),
  };

  /// Opens the result of a Motion Coach session when this device has it, and
  /// otherwise the practice history.
  Future<void> _openSession(PracticeMoment session) async {
    if (_isOpeningResult) return;
    HapticUtils.selectionClick();
    final entry = HistoryEntry.of(session.record);
    if (entry.kind.isMeasured) {
      final history = MotionSessionHistory.shared;
      _isOpeningResult = true;
      try {
        if (!history.isLoaded) await history.load();
      } on Object catch (error, stackTrace) {
        AppLogger().warning('Unable to load motion results', error, stackTrace);
      } finally {
        _isOpeningResult = false;
      }
      if (!mounted || !(ModalRoute.isCurrentOf(context) ?? true)) return;
      if (history.byId(entry.id) case final result?) {
        await openStoredSession(context, result);
        return;
      }
    }
    _store.openView(TabView.practiceHistory);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: HomeNotice.changes,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) => PageScroll(
        padding: pagePadding(context, top: 0),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _sections(
            context,
            cardLimit:
                box.maxHeight -
                pagePadding(context, top: 0, bottom: 0).vertical -
                TabTitle.heightOf(context) -
                AppSpace.s2 -
                _nextSectionStart,
          ),
        ),
      ),
    ),
  );

  /// The part of the first view that belongs to the section below the
  /// medications: the space above it and its title.
  static const double _nextSectionStart = 56;

  List<Widget> _sections(BuildContext context, {required double cardLimit}) {
    final plan = _data.plan;
    final now = _clock.now();
    final layout = HomeLayout.of(plan.priorities);
    final notice = HomeNotice.current(
      hasRecords: plan.hasHistory || plan.hasMedications,
    );
    // A medication that is not tracked anymore is a record too.
    if (notice == null && _store.schedule.isEmpty && !plan.hasHistory) {
      return [
        const TabTitle('Today'),
        const SizedBox(height: AppSpace.s2),
        FirstSteps(focus: plan.priorities.first),
      ];
    }
    final slot = plan.medicationSlotAt(now);
    // One element at a time is prominent. The button of the practice section is
    // filled only while nothing above it asks for something.
    final isCalm = slot is! DosesWaiting && notice == null;
    final lead = _lead(layout, isCalm: isCalm);
    // The card of the first choice already has the goal of this week.
    final goalAbove = switch (plan.priorities.first) {
      CareFocus.movement when lead != null && plan.week.movementGoal > 0 =>
        CareFocus.movement,
      CareFocus.speech when lead != null && plan.week.speechGoal > 0 =>
        CareFocus.speech,
      _ => null,
    };
    const gap = SizedBox(height: AppSpace.s4);
    const section = SizedBox(height: AppSpace.section);
    final medications = Reveal(child: _medications(plan, slot, now, cardLimit));
    // Doses come first for everyone who has any. Without a medication, the
    // offer to add one follows what the person chose to see first.
    final onlyOffers =
        !plan.hasMedications && layout.lead != HomeLead.medications;

    return [
      const TabTitle('Today'),
      const SizedBox(height: AppSpace.s2),
      if (!onlyOffers) medications,
      if (layout.lead == HomeLead.medications && plan.hasMedications) ...[
        gap,
        KeepsHeight(
          isOn: _keepsHeight,
          child: MedicationRows(later: [...plan.laterDosesAt(now)]),
        ),
      ],
      if (notice != null) ...[if (!onlyOffers) gap, HomeNoticeCard(notice)],
      if (lead != null) ...[
        if (!onlyOffers || notice != null)
          layout.lead == HomeLead.symptoms
              ? const SizedBox(height: AppSpace.s6)
              : gap,
        lead,
      ],
      gap,
      QuickActions(tiles: layout.tiles, onOpen: _openTile),
      if (layout.hasMotionCoachCard && motionCoachAvailable) ...[
        gap,
        _motionCoach(isFilled: false),
      ],
      if (onlyOffers) ...[gap, medications],
      section,
      Reveal(
        delay: const Duration(milliseconds: 90),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(
              title:
                  '${weekdayNames[plan.day.weekday - 1]}, '
                  '${logMonthNames[plan.day.month - 1]} ${plan.day.day}',
            ),
            const SizedBox(height: AppSpace.s1),
            KeepsHeight(
              isOn: _keepsHeight,
              child: TodayTimeline(
                plan: plan,
                now: now,
                onCard: {
                  if (slot is DosesWaiting)
                    for (final dose in slot.moment.doses) dose.key,
                },
                keepsHeight: _keepsHeight,
                onTake: (dose) =>
                    unawaited(_answer([dose], DoseMark.taken, onCard: false)),
                onOpenDose: (dose) =>
                    unawaited(_openDoses([dose], onCard: false)),
                onOpenSymptoms: (moment) => openSymptomMoment(context, moment),
                onOpenSession: (session) => unawaited(_openSession(session)),
              ),
            ),
          ],
        ),
      ),
      if (plan.hasHistory) ...[
        section,
        KeepsHeight(
          isOn: _keepsHeight,
          child: WeekRows(
            areas: [
              for (final area in layout.weekRows)
                if (area != goalAbove) area,
            ],
            plan: plan,
            symptoms: _data.symptomsThisWeek,
            now: now,
            onOpen: _store.openView,
          ),
        ),
      ],
      // The notice asks the same question.
      if (plan.priorities.first == null &&
          notice != HomeNotice.chooseAgain) ...[
        const SizedBox(height: AppSpace.s4),
        CanvasRow(
          title: focusQuestion,
          subtitle: focusEffect,
          onTap: () => unawaited(openHealthPriorities(context)),
        ),
      ],
    ];
  }

  Widget _medications(
    TodayPlan plan,
    MedicationSlot slot,
    DateTime now,
    double cardLimit,
  ) => KeepsHeight(
    isOn: _keepsHeight,
    child: ListenableBuilder(
      listenable: _recorder,
      builder: (context, _) {
        final receipt = _answeredOnCard ? _recorder.receipt : null;
        return MedicationCard(
          slot: slot,
          clock: _clock,
          receipt: receipt,
          waiting: plan.waitingMomentsAt(now),
          // The room that an answer leaves holds the larger card.
          isExpanded:
              _answeredOnCard || HomeLayout.of(plan.priorities).detailsNextDose,
          isCompact:
              HomeLayout.of(plan.priorities).lead != HomeLead.medications,
          isSaving: _recorder.isSaving,
          visit: _visit,
          roomLimit: cardLimit,
          onTake: (doses) =>
              unawaited(_answer(doses, DoseMark.taken, onCard: true)),
          onMore: (doses) => unawaited(_openDoses(doses, onCard: true)),
          onOpenMedication: (dose) {
            HapticUtils.lightImpact();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    MedicationDetailScreen(scheduleId: dose.scheduleId),
              ),
            );
          },
          onUndo: () {
            if (receipt != null) unawaited(_undo(receipt));
          },
          onAddMedication: () => _open('/editScheduleScreen'),
          onOpen: () {
            HapticUtils.selectionClick();
            _store.openView(TabView.medications);
          },
        );
      },
    ),
  );

  /// The section for the area that comes first, or null when that is the
  /// medications.
  Widget? _lead(HomeLayout layout, {required bool isCalm}) =>
      switch (layout.lead) {
        HomeLead.medications => null,
        HomeLead.symptoms => SymptomSection(
          latestToday: _data.latestSymptoms,
          onOpenHistory: () => _open('/logScreen'),
        ),
        HomeLead.movement || HomeLead.speech => switch (_data.suggestion) {
          null => null,
          ExerciseSuggestion() => _motionCoach(
            isFilled: isCalm && _data.plan.wantsPractice(isSpeech: false),
            showsGoal: _data.plan.priorities.first == CareFocus.movement,
          ),
          final VideoSuggestion video => _video(video, isCalm: isCalm),
        },
      };

  Widget _motionCoach({required bool isFilled, bool showsGoal = false}) =>
      MotionCoachCard(
        practice: _data.coach,
        progress: showsGoal ? _progress(isSpeech: false) : null,
        isFilled: isFilled,
      );

  Widget _video(VideoSuggestion video, {required bool isCalm}) {
    final isSpeech = video.isSpeech;
    final session = GuidedSession.suggested(_store, video);
    return VideoCard(
      session: session,
      onOpen: () => unawaited(openGuidedSession(context, session)),
      onOpenAll: () =>
          _openTile(isSpeech ? HomeTile.speechVideos : HomeTile.movementVideos),
      doneToday: _data.doneToday(isSpeech: isSpeech),
      progress: _progress(isSpeech: isSpeech),
      isFilled: isCalm && _data.plan.wantsPractice(isSpeech: isSpeech),
    );
  }

  /// The weekly goal, for a person who set one.
  Widget? _progress({required bool isSpeech}) {
    final week = _data.plan.week;
    final goal = isSpeech ? week.speechGoal : week.movementGoal;
    if (goal == 0) return null;
    return WeeklyGoalProgress(
      label: '${isSpeech ? 'Speech' : 'Movement'} this week',
      done: isSpeech ? week.speechDone : week.movementDone,
      goal: goal,
      color: isSpeech ? context.colors.speech : context.colors.movement,
    );
  }
}
