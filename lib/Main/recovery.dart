import 'dart:async';

import 'package:flutter/material.dart';

import '../Recovery/goal_editor_sheet.dart';
import '../Recovery/recovery_data.dart';
import '../Recovery/recovery_history_view.dart';
import '../Recovery/recovery_plan_view.dart';
import '../Recovery/session_picker_sheet.dart';
import '../motion_coach/motion_session_history.dart';
import '../services/app_logger.dart';
import '../services/care_focus.dart';
import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/recovery_log_sheet.dart';
import '../widgets/updates_while_shown.dart';

/// The Practice tab: suggestions and goals for the week, and the history of
/// completed sessions.
class RecoveryScreen extends StatefulWidget {
  /// Tour target on the Edit goals button.
  final GlobalKey? planCardKey;

  const RecoveryScreen({super.key, this.planCardKey});

  @override
  State<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends State<RecoveryScreen>
    with WidgetsBindingObserver, UpdatesWhileShown {
  static const int _planView = 0;
  static const int _historyView = 1;

  final singleton = Singleton();
  final _motionHistory = MotionSessionHistory.shared;
  late RecoverySnapshot _data = RecoverySnapshot.read(singleton);
  int _view = _planView;
  bool _playEntrance = true;
  bool _loadingMotionHistory = false;

  @override
  void initState() {
    super.initState();
    if (singleton.takeView(AppTab.practice) == TabView.practiceHistory) {
      _view = _historyView;
      unawaited(_loadMotionHistory());
    }
    singleton.addListener(_showWantedView);
    singleton.addListener(_refresh);
    CareFocusStore.shared.addListener(_refresh);
    _motionHistory.addListener(_showResults);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _motionHistory.removeListener(_showResults);
    CareFocusStore.shared.removeListener(_refresh);
    singleton.removeListener(_refresh);
    singleton.removeListener(_showWantedView);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The week and the word "Today" change overnight, with no notification.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  /// Reads the sessions again only when they changed. The singleton also
  /// notifies for medications, symptoms, sync, and navigation.
  void _refresh() {
    if (!mounted || RecoverySnapshot.versionOf(singleton) == _data.version) {
      return;
    }
    updateWhenShown();
  }

  @override
  void applyUpdate() {
    _data = RecoverySnapshot.read(singleton);
    if (_view == _historyView) unawaited(_loadMotionHistory());
  }

  /// Updates the rows that link to a Motion Coach result.
  void _showResults() {
    if (mounted && _view == _historyView) setState(() {});
  }

  /// Follows a link from another tab to one of the two views.
  void _showWantedView() {
    final wanted = singleton.takeView(AppTab.practice);
    if (wanted == null) return;
    _showView(wanted == TabView.practiceHistory ? _historyView : _planView);
  }

  void _showView(int view) {
    if (!mounted || view == _view) return;
    setState(() {
      _view = view;
      _playEntrance = false;
    });
    _refresh();
    if (view == _historyView) unawaited(_loadMotionHistory());
  }

  /// Loads the Motion Coach results that some history rows link to.
  Future<void> _loadMotionHistory() async {
    if (_motionHistory.isLoaded ||
        _loadingMotionHistory ||
        !_data.months.any(
          (month) => month.entries.any(
            (entry) => entry.kind == PracticeKind.motionCoach,
          ),
        )) {
      return;
    }
    _loadingMotionHistory = true;
    try {
      await _motionHistory.load();
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Unable to load motion results', error, stackTrace);
    } finally {
      _loadingMotionHistory = false;
    }
  }

  void _startSession(GuidedSession session) {
    singleton.setCurrentUrl(session.videoId);
    Navigator.pushNamed(context, session.playerRoute);
  }

  Future<void> _logSession() async {
    final session = await showSessionPickerSheet(
      context,
      singleton: singleton,
      plan: _data.plan,
    );
    if (session == null || !mounted) return;
    String? savedId;
    final count = await showRecoveryLogSheet(
      context: context,
      title: session.title,
      timesRecorded: (day) => timesRecordedOn(singleton, session.videoId, day),
      onSave: (completedAt) async {
        final saved = await recordGuidedSession(
          singleton,
          session,
          completedAt,
        );
        savedId = saved?.id;
        return saved?.count ?? 0;
      },
    );
    if (!mounted || count == null) return;
    HapticUtils.success();
    final id = savedId;
    showAppMessage(
      context,
      '${session.title} added to your history',
      onUndo: id == null ? null : () => unawaited(_removeSession(id)),
    );
  }

  Future<void> _editGoal() => showGoalEditorSheet(
    context,
    speechGoal: singleton.weeklySpeechExerciseGoal,
    movementGoal: singleton.weeklyPhysicalExerciseGoal,
    onSave: (speech, movement) => singleton.setTherapyGoals(
      weeklySpeech: speech,
      weeklyPhysical: movement,
    ),
  );

  Future<void> _deleteEntry(HistoryEntry entry) async {
    final hasResult = _motionHistory.byId(entry.id) != null;
    final confirmed = await showChoiceDialog<bool>(
      context,
      title: 'Remove this session?',
      message: [
        '"${entry.title}" will be removed from your history and will no longer '
            'count toward your weekly goals.',
        if (hasResult) 'Its Motion Coach results will be kept.',
      ].join(' '),
      primary: const DialogChoice('Remove session', true, isDestructive: true),
    );
    if (confirmed == true) await _removeSession(entry.id);
  }

  Future<void> _removeSession(String id) async {
    final removed = await singleton.deleteRecoverySessionById(id);
    if (!mounted) return;
    removed ? HapticUtils.mediumImpact() : HapticUtils.error();
    showAppMessage(
      context,
      removed ? 'Session removed' : "Couldn't remove this session. Try again.",
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: FloatingTabsView(
        labels: const ['Plan', 'History'],
        semanticLabel: 'Practice view',
        index: _view,
        onChanged: _showView,
        child: _view == _planView
            ? RecoveryPlanView(
                key: const ValueKey('recovery-plan'),
                data: _data,
                animateIn: _playEntrance,
                onStart: _startSession,
                onEditGoal: _editGoal,
                onLog: _logSession,
                editGoalKey: widget.planCardKey,
              )
            : RecoveryHistoryView(
                key: const ValueKey('recovery-history'),
                data: _data,
                motionHistory: _motionHistory,
                onDelete: _deleteEntry,
                onShowPlan: () => _showView(_planView),
              ),
      ),
    );
  }
}
