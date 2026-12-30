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
import 'motion_exercise_catalog.dart';
import 'motion_report_launcher.dart';
import 'motion_report_trend.dart';
import 'motion_score.dart';
import 'motion_session_history.dart';
import 'motion_session_launcher.dart';

/// How practice went over time, and every past session.
///
/// Every score shown was produced by the engine. The page also owns the
/// export and delete controls for the stored history.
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
  final ScrollController _scroll = ScrollController();

  /// The exercise the page leads with. Null follows the one practiced most.
  String? _chosen;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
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
      title: 'Export movement history?',
      message:
          'The text contains your scores and reports. It is not encrypted, so '
          'anyone who receives it can read it.',
      primary: const DialogChoice<bool>('Export history', true),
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
          subject: 'ParkiWell movement history',
          sharePositionOrigin: origin,
        ),
      );
    } on Object {
      if (!mounted) return;
      showAppMessage(context, "Couldn't export your history. Try again.");
    }
  }

  Future<void> _confirmClear() async {
    final bool? clear = await showChoiceDialog<bool>(
      context,
      title: 'Delete movement history?',
      message:
          'All Motion Coach scores and reports will be permanently deleted '
          'from this device, and from your account if they were backed up.',
      primary: const DialogChoice<bool>(
        'Delete history',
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
        showAppMessage(context, "Couldn't delete your history. Try again.");
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _open(MotionSessionRecord record) async {
    HapticUtils.lightImpact();
    await openStoredSession(context, record, history: widget.history);
    // The report offers to delete the session.
    if (mounted) setState(() {});
  }

  Future<void> _practice(MotionExerciseDefinition exercise) async {
    await startMotionExercise(context, exercise, history: widget.history);
    if (mounted) setState(() {});
  }

  void _lead(String exerciseId) {
    HapticUtils.selectionClick();
    setState(() => _chosen = exerciseId);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      unawaited(
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool busy = _loading || _clearing;
    final bool hasEntries = widget.history.entries.isNotEmpty;
    return AppPage(
      title: 'Movement progress',
      actions: <Widget>[
        if (!_loading && !_loadFailed && hasEntries)
          PopupMenuButton<bool>(
            key: _actionsKey,
            tooltip: 'Movement history options',
            enabled: !_clearing,
            borderRadius: BorderRadius.circular(24),
            onSelected: (bool export) =>
                unawaited(export ? _export() : _confirmClear()),
            itemBuilder: (BuildContext context) => const <PopupMenuEntry<bool>>[
              PopupMenuItem<bool>(
                padding: AppSpace.menuItem,
                value: true,
                child: Text('Export history'),
              ),
              PopupMenuItem<bool>(
                padding: AppSpace.menuItem,
                value: false,
                child: Text('Delete history'),
              ),
            ],
            child: const _MenuGlyph(),
          ),
      ],
      body: busy
          ? Center(
              child: CircularProgressIndicator(
                semanticsLabel: _clearing
                    ? 'Deleting history'
                    : 'Loading history',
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
    final Set<String> practiced = <String>{
      for (final MotionSessionRecord entry in entries)
        for (final MotionSessionStep step in entry.steps)
          if (step.overallScore != null) step.exerciseId,
    };
    final String? lead = practiced.contains(_chosen)
        ? _chosen
        : history.mostPracticedExerciseId;
    final MotionExerciseDefinition? leadExercise = _exerciseById(lead);
    final EdgeInsets padding = pagePadding(context);
    return PageScroll.slivers(
      controller: _scroll,
      slivers: <Widget>[
        SliverPadding(
          padding: padding.copyWith(bottom: 0),
          sliver: SliverList.list(
            children: <Widget>[
              if (lead != null) ...<Widget>[
                Reveal(
                  child: MotionReportTrend(
                    key: ValueKey<String>(lead),
                    title: exerciseName(lead),
                    sessions: history.resultsFor(lead),
                    scoredCount: history.scoredCountFor(lead),
                    onPractice: leadExercise == null
                        ? null
                        : () => unawaited(_practice(leadExercise)),
                  ),
                ),
                const SizedBox(height: AppSpace.section),
              ],
              const SectionHeading(title: 'All exercises'),
              const SizedBox(height: AppSpace.heading),
              _Totals(history: history),
              if (practiced.length > 1) ...<Widget>[
                const SizedBox(height: AppSpace.section),
                const SectionHeading(
                  title: 'Other exercises',
                  description: 'Your latest movement match score for each one.',
                ),
                const SizedBox(height: AppSpace.heading),
                GroupedSection(
                  children: <Widget>[
                    for (final String id in practiced)
                      if (id != lead)
                        GroupedRow(
                          title: exerciseName(id),
                          subtitle: _scoredSessions(history.scoredCountFor(id)),
                          value:
                              '${history.lastResultFor(id)!.score.round()}/100',
                          onTap: () => _lead(id),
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
              onTap: () => unawaited(_open(entries[index])),
            ),
          ),
        ),
      ],
    );
  }

  /// Says that old sessions are removed, early enough to export them.
  static String? _limitNote(int count) {
    const int limit = MotionSessionHistory.maximumEntries;
    if (count < limit - 50) return null;
    return 'This device keeps your latest $limit sessions. When there are '
        'more, the oldest ones are removed from this device. To keep a copy, '
        'export your history from the menu at the top.';
  }

  static String _scoredSessions(int count) =>
      count == 1 ? '1 scored session' : '$count scored sessions';
}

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
      title: "Couldn't load your movement history",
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
      title: 'No movement results yet',
      body:
          'After you complete an exercise with Motion Coach, your score and '
          'report will appear here.',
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

  static String _count(int count, String unit) =>
      '$count $unit${count == 1 ? '' : 's'}';

  @override
  Widget build(BuildContext context) {
    final int streak = history.currentStreakDays();
    final List<(String, String)> totals = <(String, String)>[
      (_count(history.sessionsInLastWeek(), 'session'), 'In the last 7 days'),
      (_count(history.entries.length, 'session'), 'In your history'),
      if (streak > 0) (_count(streak, 'day'), 'Current streak'),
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
    final String when = sessionTimeLabel(context, record.completedAt);
    final List<String> facts = <String>[
      '$count ${count == 1 ? 'repetition' : 'repetitions'}',
      if (record.endedEarly) 'Ended early',
    ];
    final String title = record.report == null
        ? record.routineName
        : exerciseName(record.report!.exerciseId);
    final double? score = record.overallScore;
    return Semantics(
      container: true,
      button: true,
      label:
          '$title. $when. ${facts.join('. ')}. '
          '${score == null ? 'No score' : 'Score ${score.round()} out of 100'}',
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
                  child: AdaptiveRow(
                    trailing: Text(
                      score == null ? 'No score' : '${score.round()}/100',
                      style: score == null ? text.bodyMedium : text.titleMedium,
                    ),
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
