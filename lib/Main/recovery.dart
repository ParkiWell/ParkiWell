import 'dart:async';

import 'package:flutter/material.dart';

import '../Manage/confirm_delete.dart';
import '../Recovery/goal_editor_sheet.dart';
import '../Recovery/open_guided_session.dart';
import '../Recovery/other_movement_sheet.dart';
import '../Recovery/recovery_data.dart';
import '../Recovery/recovery_history_view.dart';
import '../Recovery/recovery_plan_view.dart';
import '../Recovery/session_picker_sheet.dart';
import '../motion_coach/motion_session_history.dart';
import '../services/app_logger.dart';
import '../services/care_focus.dart';
import '../services/feature_flags.dart';
import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/recovery_log_sheet.dart';
import '../widgets/updates_while_shown.dart';

/// The Practice tab: suggestions and goals for the week, and the history of
/// completed sessions.
class RecoveryScreen extends StatefulWidget {
  const RecoveryScreen({super.key});

  @override
  State<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends State<RecoveryScreen>
    with WidgetsBindingObserver, UpdatesWhileShown {
  static final List<TabView> _views = TabView.of(AppTab.practice);

  final singleton = Singleton();
  final _motionHistory = MotionSessionHistory.shared;
  late RecoverySnapshot _data = RecoverySnapshot.read(singleton);
  TabView _view = TabView.practicePlan;
  bool _playEntrance = true;
  bool _loadingMotionHistory = false;

  @override
  void initState() {
    super.initState();
    _view = singleton.takeView(AppTab.practice) ?? _view;
    if (_view == TabView.practiceHistory) unawaited(_loadMotionHistory());
    singleton.addListener(_showWantedView);
    singleton.addListener(_refresh);
    CareFocusStore.shared.addListener(_refresh);
    FeatureFlags.shared.addListener(_refresh);
    _motionHistory.addListener(_showResults);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _motionHistory.removeListener(_showResults);
    CareFocusStore.shared.removeListener(_refresh);
    FeatureFlags.shared.removeListener(_refresh);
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
    if (_view == TabView.practiceHistory) unawaited(_loadMotionHistory());
  }

  /// Updates the rows that link to a Motion Coach result.
  void _showResults() {
    if (mounted && _view == TabView.practiceHistory) setState(() {});
  }

  /// Follows a link from another tab to one of the two views.
  void _showWantedView() {
    if (singleton.takeView(AppTab.practice) case final view?) _showView(view);
  }

  void _showView(TabView view) {
    if (!mounted || view == _view) return;
    setState(() {
      _view = view;
      _playEntrance = false;
    });
    _refresh();
    if (view == TabView.practiceHistory) unawaited(_loadMotionHistory());
  }

  /// Loads the Motion Coach results that some history rows link to.
  Future<void> _loadMotionHistory() async {
    if (_motionHistory.isLoaded ||
        _loadingMotionHistory ||
        !_data.entries.any((entry) => entry.kind.isMeasured)) {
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

  void _openSession(GuidedSession session) =>
      unawaited(openGuidedSession(context, session));

  Future<void> _logSession() async {
    final kind = await showLogKindSheet(context);
    if (kind == null || !mounted) return;
    if (kind == LogKind.otherMovement) {
      final added = await showOtherMovementSheet(context, singleton);
      if (added != null && mounted) _confirmAdded(added.name, added.id);
      return;
    }
    final session = await showSessionPickerSheet(
      context,
      singleton: singleton,
      kind: kind,
    );
    if (session == null || !mounted) return;
    String? savedId;
    final count = await showRecoveryLogSheet(
      context: context,
      title: session.title,
      timesRecorded: (day) => timesRecordedOn(singleton, session.videoId, day),
      onSave: (completedAt) async {
        savedId = await session.save(completedAt);
        return savedId == null ? 0 : 1;
      },
    );
    final id = savedId;
    if (mounted && count != null && id != null) {
      _confirmAdded(session.title, id);
    }
  }

  void _confirmAdded(String title, String id) {
    HapticUtils.success();
    showAppMessage(
      context,
      '$title added to your history',
      onUndo: () => unawaited(_removeSession(id)),
      records: singleton,
      canUndo: () =>
          singleton.recoverySessions.any((session) => session['id'] == id),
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
    final confirmed = await confirmDelete(
      context,
      title: 'Remove this session?',
      message: [
        '"${entry.title}" will be removed from your history and will no longer '
            'count toward your weekly goals.',
        if (hasResult) "You'll keep its Motion Coach results.",
      ].join(' '),
      keepLabel: 'Keep session',
      deleteLabel: 'Remove session',
    );
    if (confirmed) await _removeSession(entry.id);
  }

  Future<void> _removeSession(String id) async {
    var removed = false;
    try {
      removed = await singleton.deleteRecoverySessionById(id);
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Practice could not be removed', error, stackTrace);
    }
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
        title: 'Practice',
        labels: const ['Plan', 'History'],
        semanticLabel: 'Practice view',
        index: _views.indexOf(_view),
        onChanged: (index) => _showView(_views[index]),
        child: _view == TabView.practicePlan
            ? RecoveryPlanView(
                key: const ValueKey('recovery-plan'),
                data: _data,
                animateIn: _playEntrance,
                onOpen: _openSession,
                onEditGoal: _editGoal,
                onLog: _logSession,
              )
            : RecoveryHistoryView(
                key: const ValueKey('recovery-history'),
                data: _data,
                motionHistory: _motionHistory,
                onDelete: _deleteEntry,
                onLog: _logSession,
                onShowPlan: () => _showView(TabView.practicePlan),
              ),
      ),
    );
  }
}
