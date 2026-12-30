import 'dart:async';

import 'package:flutter/material.dart';

import '../Manage/symptom_shortcuts.dart';
import '../Recovery/recovery_data.dart';
import '../home/dose_question.dart';
import '../home/dose_recorder.dart';
import '../home/dose_sheet.dart';
import '../home/home_clock.dart';
import '../home/home_notice.dart';
import '../home/keeps_height.dart';
import '../home/medication_card.dart';
import '../home/medication_rows.dart';
import '../home/motion_coach_card.dart';
import '../home/quick_actions.dart';
import '../home/symptom_section.dart';
import '../home/today_timeline.dart';
import '../home/video_card.dart';
import '../home/week_rows.dart';
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_exercise_catalog.dart';
import '../motion_coach/motion_report_launcher.dart' show openStoredSession;
import '../motion_coach/motion_session_history.dart';
import '../profile/care_focus_view.dart';
import '../services/app_logger.dart';
import '../services/care_focus.dart';
import '../services/feature_flags.dart';
import '../services/home_layout.dart';
import '../services/practice_suggestion.dart';
import '../services/record_rows.dart';
import '../services/today_plan.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../utils/log_timestamp.dart';
import '../widgets/app_feedback.dart';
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
  _HomeData._({
    required this.version,
    required this.plan,
    required this.symptomsThisWeek,
    required this.suggestion,
    required this.nextExercise,
  });

  factory _HomeData.read(Singleton store, DateTime now) {
    final plan = TodayPlan.build(
      schedule: store.schedule,
      scheduleIds: store.scheduleIDs,
      doses: store.doses,
      log: store.log,
      recoverySessions: store.recoverySessions,
      movementGoal: store.weeklyPhysicalExerciseGoal,
      speechGoal: store.weeklySpeechExerciseGoal,
      priorities: CareFocusStore.shared.priorities,
      now: now,
    );
    final monday = PracticeWeek.startOf(now);
    final nextMonday = DateTime(monday.year, monday.month, monday.day + 7);
    final hasUsedCoach = store.recoverySessions.any(
      (session) =>
          session['video_id']?.toString().startsWith(
            Singleton.motionSessionIdPrefix,
          ) ??
          false,
    );
    return _HomeData._(
      version: store.healthDataVersion,
      plan: plan,
      symptomsThisWeek: [
        for (final row in store.log)
          if (parseLogTimestamp(SymptomRow(row).time) case final at?
              when !at.isBefore(monday) && at.isBefore(nextMonday))
            at,
      ],
      suggestion: practiceSuggestionOf(store),
      nextExercise: hasUsedCoach
          ? suggestExercise(store.recoverySessions).exercise
          : null,
    );
  }

  final int version;
  final TodayPlan plan;
  final List<DateTime> symptomsThisWeek;

  /// The practice to lead with.
  final PracticeSuggestion? suggestion;

  /// The exercise that Motion Coach names, or null for a person who has not
  /// used it.
  final MotionExerciseDefinition? nextExercise;

  /// The name of the last session of today for which [test] is true.
  String? doneToday(bool Function(PracticeMoment session) test) {
    final done = plan.practice.where(test).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    final title = motionSessionTitle(done.lastOrNull?.title ?? '');
    return title.isEmpty ? null : title;
  }

  SymptomMoment? get latestSymptom => plan.symptoms.isEmpty
      ? null
      : plan.symptoms.reduce((a, b) => a.at.isAfter(b.at) ? a : b);
}

class _HomeScreenState extends State<HomeScreen> with UpdatesWhileShown {
  final Singleton _store = Singleton();
  final DoseRecorder _recorder = DoseRecorder();
  late final HomeClock _clock = HomeClock(widget.readClock);
  late final AppLifecycleListener _lifecycle;
  late _HomeData _data = _HomeData.read(_store, _clock.now());
  late String _phaseKey = _data.plan.phaseKeyAt(_clock.now());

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
    if (!onCard) {
      showAppMessage(
        context,
        '${report.message(context)}.',
        onUndo: () => unawaited(_undo()),
      );
    }
  }

  Future<void> _undo() async {
    final report = await _recorder.undoLast();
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

  void _openVideo(GuidedSession session) {
    _store.setCurrentUrl(session.videoId);
    Navigator.pushNamed(context, session.playerRoute);
  }

  /// Opens the result of a Motion Coach session when this device has it, and
  /// otherwise the practice history.
  Future<void> _openSession(PracticeMoment session) async {
    if (_isOpeningResult) return;
    HapticUtils.selectionClick();
    if (session.isMotionCoach) {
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
      if (history.byId(session.id) case final result?) {
        await openStoredSession(context, result);
        return;
      }
    }
    _store.openView(TabView.practiceHistory);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: HomeNotice.changes,
    builder: (context, _) => PageScroll(
      padding: pagePadding(context),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _sections(context),
      ),
    ),
  );

  List<Widget> _sections(BuildContext context) {
    final plan = _data.plan;
    final now = _clock.now();
    final layout = HomeLayout.of(plan.priorities);
    final notice = HomeNotice.current(
      hasRecords: plan.hasHistory || plan.hasMedications,
    );
    final slot = switch (plan.medicationSlotAt(now)) {
      // The card for a new person would compete with the notice.
      NoMedications() when notice != null => const NoMedications(isCard: false),
      final slot => slot,
    };
    // One element at a time is prominent. The button of the practice section is
    // filled only while nothing above it asks for something.
    final isCalm =
        slot is! DosesWaiting &&
        !(slot is NoMedications && slot.isCard) &&
        notice == null;
    final lead = _lead(layout, isCalm: isCalm);
    const gap = SizedBox(height: AppSpace.s4);
    const section = SizedBox(height: AppSpace.section);

    return [
      Reveal(child: _medications(plan, slot, now)),
      if (layout.lead == HomeLead.medications && plan.hasMedications) ...[
        gap,
        KeepsHeight(
          isOn: _keepsHeight,
          child: MedicationRows(later: [...plan.laterDosesAt(now)]),
        ),
      ],
      if (notice != null) ...[gap, HomeNoticeCard(notice)],
      if (lead != null) ...[
        layout.lead == HomeLead.symptoms
            ? const SizedBox(height: AppSpace.s6)
            : gap,
        lead,
      ],
      gap,
      QuickActions(
        tiles: layout.tiles,
        logSymptomKey: widget.logSymptomKey,
        onOpen: _openTile,
      ),
      if (layout.hasMotionCoachCard && motionCoachAvailable) ...[
        gap,
        _motionCoach(isFilled: false),
      ],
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
                onOpenSymptoms: () => _open('/logScreen'),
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
            areas: layout.weekRows,
            plan: plan,
            symptoms: _data.symptomsThisWeek,
            now: now,
            onOpen: _store.openView,
          ),
        ),
      ],
      const SizedBox(height: AppSpace.s4),
      CanvasRow(
        title: 'Choose what Home shows first',
        subtitle: describePriorities(plan.priorities),
        onTap: () => unawaited(openHealthPriorities(context)),
      ),
    ];
  }

  Widget _medications(TodayPlan plan, MedicationSlot slot, DateTime now) =>
      KeepsHeight(
        isOn: _keepsHeight,
        child: ListenableBuilder(
          listenable: _recorder,
          builder: (context, _) => MedicationCard(
            key: widget.nextStepKey,
            slot: slot,
            clock: _clock,
            receipt: _answeredOnCard ? _recorder.receipt : null,
            waiting: plan.waitingMomentsAt(now),
            // The room that an answer leaves holds the larger card.
            isExpanded:
                _answeredOnCard ||
                plan.priorities.includes(CareFocus.medications),
            isSaving: _recorder.isSaving,
            visit: _visit,
            onTake: (doses) =>
                unawaited(_answer(doses, DoseMark.taken, onCard: true)),
            onMore: (doses) => unawaited(_openDoses(doses, onCard: true)),
            onUndo: () => unawaited(_undo()),
            onAddMedication: () => _open('/editScheduleScreen'),
            onOpen: () {
              HapticUtils.selectionClick();
              _store.openView(TabView.medications);
            },
          ),
        ),
      );

  /// The section for the area that comes first, or null when that is the
  /// medications.
  Widget? _lead(HomeLayout layout, {required bool isCalm}) =>
      switch (layout.lead) {
        HomeLead.medications => null,
        HomeLead.symptoms => SymptomSection(
          key: widget.logSymptomKey,
          latestToday: _data.latestSymptom,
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

  Widget _motionCoach({required bool isFilled, bool showsGoal = false}) {
    final next = _data.nextExercise;
    return MotionCoachCard(
      key: widget.motionCoachKey,
      next: next,
      onOpenNext: next == null ? null : () => openMotionExercise(context, next),
      onOpenAll: () => openMotionCoach(context),
      doneToday: _data.doneToday((session) => session.isMotionCoach),
      progress: showsGoal ? _progress(isSpeech: false) : null,
      isFilled: isFilled,
    );
  }

  Widget _video(VideoSuggestion video, {required bool isCalm}) {
    final isSpeech = video.isSpeech;
    final catalog = isSpeech ? _store.speeches : _store.exercises;
    final session = GuidedSession.fromCatalog(
      video.videoId,
      isSpeech ? PracticeKind.speech : PracticeKind.movement,
      catalog[video.videoId],
    );
    return VideoCard(
      session: session,
      onOpen: () => _openVideo(session),
      onOpenAll: () =>
          _openTile(isSpeech ? HomeTile.speechVideos : HomeTile.movementVideos),
      doneToday: _data.doneToday((done) => done.isSpeech == isSpeech),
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
      label: 'Weekly goal',
      done: isSpeech ? week.speechDone : week.movementDone,
      goal: goal,
      color: isSpeech ? context.colors.speech : context.colors.movement,
    );
  }
}
