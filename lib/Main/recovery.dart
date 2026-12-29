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
import '../widgets/floating_tabs_view.dart';
import '../widgets/recovery_log_sheet.dart';

/// The Recovery tab: a plan for the week and the history of past sessions.
class RecoveryScreen extends StatefulWidget {
  /// Tour target on the Edit goal button.
  final GlobalKey? planCardKey;

  const RecoveryScreen({super.key, this.planCardKey});

  @override
  State<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends State<RecoveryScreen>
    with WidgetsBindingObserver {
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
    singleton.addListener(_refresh);
    CareFocusStore.shared.addListener(_refresh);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CareFocusStore.shared.removeListener(_refresh);
    singleton.removeListener(_refresh);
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
    setState(() => _data = RecoverySnapshot.read(singleton));
    if (_view == _historyView) unawaited(_loadMotionHistory());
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

  /// Loads the motion coach results that some history rows link to.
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
      if (mounted) setState(() {});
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
    final count = await showRecoveryLogSheet(
      context: context,
      title: session.title,
      onSave: (completedAt) =>
          recordGuidedSession(singleton, session, completedAt),
    );
    if (!mounted || count == null) return;
    HapticUtils.success();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          // A SnackBar with an action persists by default. This one must
          // leave by itself, or it stays over every screen opened after it.
          persist: false,
          duration: const Duration(seconds: 6),
          content: Text('${session.title} added to History.'),
          action: SnackBarAction(
            label: 'View',
            onPressed: () => _showView(_historyView),
          ),
        ),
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Remove from history?'),
        content: Text(
          'This removes “${entry.title}” from your history and from the '
          'count for its week.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final deleted = await singleton.deleteRecoverySessionById(entry.id);
    if (!mounted) return;
    deleted ? HapticUtils.mediumImpact() : HapticUtils.error();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            deleted
                ? 'Session removed from History.'
                : 'This session could not be removed. Try again.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: FloatingTabsView(
        labels: const ['Plan', 'History'],
        semanticLabel: 'Recovery view',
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
