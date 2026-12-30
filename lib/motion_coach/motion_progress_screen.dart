import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/empty_state.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/status_card.dart';
import 'motion_disclosure.dart';
import 'motion_exercise_catalog.dart';
import 'motion_report_launcher.dart';
import 'motion_report_trend.dart';
import 'motion_score.dart';
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';

/// Motion Coach results: how much the person practiced, each exercise, and
/// every past session. The match score comes last, inside an exercise.
///
/// The page also owns the export and delete controls for the stored results.
class MotionProgressScreen extends StatefulWidget {
  const MotionProgressScreen({super.key, required this.history});

  final MotionSessionHistory history;

  @override
  State<MotionProgressScreen> createState() => _MotionProgressScreenState();
}

class _MotionProgressScreenState extends State<MotionProgressScreen> {
  bool _loading = true;
  bool _loadFailed = false;
  bool _clearing = false;
  final GlobalKey _actionsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!_loading) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    try {
      if (!widget.history.isLoaded) await widget.history.load();
    } on Object {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _export() async {
    final confirmed = await showChoiceDialog<bool>(
      context,
      title: 'Export Motion Coach results?',
      message:
          'This shares your scores and reports as text for use in other '
          "software. ParkiWell can't restore from it. The text is not "
          'encrypted, so anyone who receives it can read it.',
      primary: const DialogChoice<bool>('Export results', true),
    );
    if (confirmed != true || !mounted) return;
    HapticUtils.lightImpact();
    try {
      final anchor = _actionsKey.currentContext?.findRenderObject();
      final origin = anchor is RenderBox && anchor.hasSize
          ? anchor.localToGlobal(Offset.zero) & anchor.size
          : null;
      await SharePlus.instance.share(
        ShareParams(
          text: widget.history.exportJson(),
          subject: 'ParkiWell Motion Coach results',
          sharePositionOrigin: origin,
        ),
      );
    } on Object {
      if (!mounted) return;
      showAppMessage(context, "Couldn't export your results. Try again.");
    }
  }

  Future<void> _confirmClear() async {
    final bool? clear = await showChoiceDialog<bool>(
      context,
      title: 'Delete all Motion Coach results?',
      message:
          'All Motion Coach scores and reports will be permanently deleted '
          'from this device, and from your account if they were backed up. '
          "Your practice history won't change.",
      primary: const DialogChoice<bool>(
        'Delete all results',
        true,
        isDestructive: true,
      ),
    );
    if (clear != true || !mounted) return;
    setState(() => _clearing = true);
    HapticUtils.mediumImpact();
    try {
      await Singleton().deleteAllMotionSessions(history: widget.history);
    } on Object {
      if (mounted) {
        showAppMessage(context, "Couldn't delete your results. Try again.");
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  void _open(MotionSessionRecord record) {
    HapticUtils.lightImpact();
    unawaited(openStoredSession(context, record, history: widget.history));
  }

  void _practice(MotionExerciseDefinition exercise) => unawaited(
    startMotionExercise(context, exercise, history: widget.history),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.history,
    builder: (BuildContext context, _) => _page(),
  );

  Widget _page() {
    final bool busy = _loading || _clearing;
    final bool hasEntries = widget.history.entries.isNotEmpty;
    return AppPage(
      title: 'Motion Coach results',
      actions: <Widget>[
        if (!_loading && !_loadFailed && hasEntries)
          PopupMenuButton<bool>(
            key: _actionsKey,
            tooltip: 'Results options',
            enabled: !_clearing,
            borderRadius: BorderRadius.circular(24),
            onSelected: (bool export) =>
                unawaited(export ? _export() : _confirmClear()),
            itemBuilder: (BuildContext context) => <PopupMenuEntry<bool>>[
              const PopupMenuItem<bool>(
                padding: AppSpace.menuItem,
                value: true,
                child: Text('Export results'),
              ),
              PopupMenuItem<bool>(
                padding: AppSpace.menuItem,
                value: false,
                child: Text(
                  'Delete all results',
                  style: TextStyle(color: context.colors.error),
                ),
              ),
            ],
            child: const _MenuGlyph(),
          ),
      ],
      body: busy
          ? Center(
              child: CircularProgressIndicator(
                semanticsLabel: _clearing
                    ? 'Deleting results'
                    : 'Loading results',
              ),
            )
          : _loadFailed
          ? _LoadFailed(onRetry: () => unawaited(_load()))
          : hasEntries
          // The page reports the room under its bars to the body only.
          ? Builder(builder: _buildContent)
          : const _Empty(),
    );
  }

  Widget _buildContent(BuildContext context) {
    final MotionSessionHistory history = widget.history;
    final List<MotionSessionRecord> entries = history.entries;
    final List<ExercisePractice> practiced = history.practiceByExercise;
    final EdgeInsets padding = pagePadding(context);
    return PageScroll.slivers(
      slivers: <Widget>[
        SliverPadding(
          padding: padding.copyWith(bottom: 0),
          sliver: SliverList.list(
            children: <Widget>[
              Reveal(child: _Totals(history: history)),
              if (practiced.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpace.section),
                const SectionHeading(title: 'Exercises'),
                const SizedBox(height: AppSpace.heading),
                GroupedSection(
                  children: <Widget>[
                    for (final ExercisePractice practice in practiced)
                      _ExerciseResults(
                        key: ValueKey<String>(practice.exerciseId),
                        practice: practice,
                        history: history,
                        onPractice: _practice,
                      ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpace.section),
              SectionHeading(
                title: 'Past sessions',
                description: _limitNote(entries.length),
              ),
              const SizedBox(height: AppSpace.s1),
            ],
          ),
        ),
        SliverPadding(
          padding: padding.copyWith(top: 0),
          sliver: SliverList.separated(
            itemCount: entries.length,
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: context.colors.divider),
            itemBuilder: (_, int index) => _SessionRow(
              record: entries[index],
              onTap: () => _open(entries[index]),
            ),
          ),
        ),
      ],
    );
  }

  /// Says that old sessions are removed, early enough to keep a copy.
  static String? _limitNote(int count) {
    const int limit = MotionSessionHistory.maximumEntries;
    if (count < limit - 50) return null;
    return 'This device keeps your latest $limit sessions and removes the '
        'oldest ones after that. To keep a copy of them, export a backup file '
        'in Profile, under Backup and data.';
  }
}

/// One practiced exercise: how often and how much, and the scores after a tap.
class _ExerciseResults extends StatelessWidget {
  const _ExerciseResults({
    super.key,
    required this.practice,
    required this.history,
    required this.onPractice,
  });

  final ExercisePractice practice;
  final MotionSessionHistory history;
  final ValueChanged<MotionExerciseDefinition> onPractice;

  @override
  Widget build(BuildContext context) {
    final String id = practice.exerciseId;
    final MotionExerciseDefinition? exercise = _exerciseById(id);
    return MotionDisclosure(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            exerciseName(id),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 2),
          MetadataLine(<String>[
            _count(practice.sessions, 'session'),
            _count(practice.repetitions, 'repetition'),
          ]),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (practice.last case final DateTime last) ...<Widget>[
            Text('Last practiced: ${sessionTimeLabel(context, last)}'),
            const SizedBox(height: AppSpace.s4),
          ],
          MotionReportTrend(
            sessions: history.resultsFor(id),
            scoredCount: history.scoredCountFor(id),
            hasMeasuredReference: hasMeasuredReference(id),
          ),
          if (exercise != null && exercise.isMeasurable) ...<Widget>[
            const SizedBox(height: AppSpace.s4),
            ModernButton(
              text: 'Practice again',
              isOutlined: true,
              onPressed: () => onPractice(exercise),
            ),
          ],
        ],
      ),
    );
  }
}

String _count(int count, String unit) => '$count $unit${count == 1 ? '' : 's'}';

MotionExerciseDefinition? _exerciseById(String? id) {
  for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
    if (exercise.exerciseId == id) return exercise;
  }
  return null;
}

/// Name of an exercise for display. An exercise the app no longer has keeps
/// a readable form of its identifier.
String exerciseName(String id) =>
    _exerciseById(id)?.shortTitle ?? id.replaceAll('_', ' ');

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => PageScroll(
    child: StatusCard(
      title: "Couldn't load your results",
      lines: const <String>['Your sessions are still stored on this device.'],
      tone: StatusTone.attention,
      isLive: true,
      actions: <Widget>[ModernButton(text: 'Try again', onPressed: onRetry)],
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => PageScroll(
    child: EmptyState(
      title: 'No results yet',
      body:
          'Complete an exercise with Motion Coach to see your score and '
          'report here.',
      actionLabel: 'Choose an exercise',
      onAction: () => Navigator.of(context).maybePop(),
    ),
  );
}

/// The glass circle of the history menu, sized like a [GlassIconButton].
class _MenuGlyph extends StatelessWidget {
  const _MenuGlyph();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: Glass(
        borderRadius: BorderRadius.circular(24),
        shadow: false,
        child: SizedBox.square(
          dimension: 48,
          child: Icon(
            AppIcons.more,
            size: 22,
            color: context.colors.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// Counts over every exercise, without a card.
class _Totals extends StatelessWidget {
  const _Totals({required this.history});

  final MotionSessionHistory history;

  @override
  Widget build(BuildContext context) {
    final List<(String, String)> totals = <(String, String)>[
      (_count(history.sessionsThisWeek(), 'session'), 'This week'),
      (_count(history.entries.length, 'session'), 'In total'),
      (_count(history.totalRepetitions, 'repetition'), 'In total'),
    ];
    final TextTheme text = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final int columns = usesLargeText(context)
            ? 1
            : box.maxWidth >= 520
            ? totals.length
            : 2;
        const double gap = AppSpace.s4;
        final double width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: AppSpace.s4,
          children: <Widget>[
            for (final (String value, String label) in totals)
              SizedBox(
                width: width,
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(value, style: text.titleLarge),
                      Text(label, style: text.bodyMedium),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.record, required this.onTap});

  final MotionSessionRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final AppColors colors = context.colors;
    final int count = record.completedRepetitions;
    final String when = recordTimeLabel(context, record);
    final List<String> facts = <String>[
      '$count ${count == 1 ? 'repetition' : 'repetitions'}',
      if (record.endedEarly) 'Ended early',
      if (record.assessedSteps == 0) 'Not measured',
    ];
    final String title = record.isSingleExercise
        ? exerciseName(record.steps.first.exerciseId)
        : record.routineName;
    return Semantics(
      container: true,
      button: true,
      label: '$title. $when. ${facts.join('. ')}',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.chip),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.s4),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(title, style: text.titleMedium),
                      const SizedBox(height: 2),
                      Text(when, style: text.bodyMedium),
                      MetadataLine(facts),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.s2),
                Icon(
                  AppIcons.forward,
                  size: scaledIconSize(context, 18),
                  color: colors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
