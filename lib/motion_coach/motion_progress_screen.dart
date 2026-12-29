import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/silk.dart';
import 'motion_exercise_catalog.dart';
import 'motion_report_launcher.dart';
import 'motion_report_trend.dart';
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
      await widget.history.load();
    } on Object {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _export() async {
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to export your history right now.'),
        ),
      );
    }
  }

  Future<void> _confirmClear() async {
    final bool? clear = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Delete movement history?'),
        content: const Text(
          'Every saved score and report will be removed from this phone, and '
          'from your account if you back up results. You cannot undo this.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (clear != true || !mounted) return;
    setState(() => _clearing = true);
    HapticUtils.mediumImpact();
    try {
      await Singleton().deleteAllMotionSessions(history: widget.history);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete history. Try again.')),
        );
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
            tooltip: 'Manage movement history',
            enabled: !_clearing,
            borderRadius: BorderRadius.circular(24),
            onSelected: (bool export) =>
                unawaited(export ? _export() : _confirmClear()),
            itemBuilder: (BuildContext context) => const <PopupMenuEntry<bool>>[
              PopupMenuItem<bool>(value: true, child: Text('Export history')),
              PopupMenuItem<bool>(value: false, child: Text('Delete history')),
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
    return CustomScrollView(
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
                    onPractice: leadExercise == null
                        ? null
                        : () => unawaited(_practice(leadExercise)),
                  ),
                ),
                const SizedBox(height: 30),
              ],
              _Totals(history: history),
              if (practiced.length > 1) ...<Widget>[
                const SizedBox(height: AppSpace.section),
                const SectionHeading(title: 'Other exercises'),
                const SizedBox(height: 14),
                GroupedSection(
                  children: <Widget>[
                    for (final String id in practiced)
                      if (id != lead)
                        GroupedRow(
                          title: exerciseName(id),
                          subtitle: _times(history.resultsFor(id).length),
                          value: '${history.lastResultFor(id)!.score.round()}',
                          onTap: () => _lead(id),
                        ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpace.section),
              const SectionHeading(title: 'Past sessions'),
              const SizedBox(height: 6),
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

  static String _times(int count) =>
      count == 1 ? 'Scored once' : 'Scored $count times';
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
  Widget build(BuildContext context) => ListView(
    padding: pagePadding(context),
    children: <Widget>[
      const SectionHeading(
        title: 'History could not be loaded',
        description: 'Your sessions are still on this phone.',
      ),
      const SizedBox(height: 20),
      ModernButton(text: 'Try again', isOutlined: true, onPressed: onRetry),
    ],
  );
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return ListView(
      padding: pagePadding(context),
      children: <Widget>[
        Reveal(
          child: HeroSurface(
            seed: 0.85,
            padding: const EdgeInsets.fromLTRB(26, 34, 26, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Your first session starts this page',
                  style: text.headlineLarge?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 12),
                Text(
                  'Every score and written report is kept here, so you can see '
                  'how your movement changes.',
                  style: text.bodyLarge?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 28),
                ModernButton(
                  text: 'Choose an exercise',
                  backgroundColor: Colors.white,
                  textColor: AppTheme.lightColors.primaryDark,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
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

/// Four counts on the canvas, without a card.
class _Totals extends StatelessWidget {
  const _Totals({required this.history});

  final MotionSessionHistory history;

  @override
  Widget build(BuildContext context) {
    final double? average = history.recentAverageScore();
    final List<(String, String)> totals = <(String, String)>[
      ('${history.entries.length}', 'Sessions'),
      ('${history.sessionsInLastWeek()}', 'This week'),
      ('${history.currentStreakDays()}', 'Day streak'),
      if (average != null) ('${average.round()}', 'Recent average'),
    ];
    final TextTheme text = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final bool wide =
            box.maxWidth >= 520 &&
            MediaQuery.textScalerOf(context).scale(10) <= 14;
        final int columns = wide ? totals.length : 2;
        const double gap = 20;
        final double width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: 18,
          children: <Widget>[
            for (final (String value, String label) in totals)
              SizedBox(
                width: width,
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(value, style: text.headlineLarge),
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
    final String detail = <String>[
      MaterialLocalizations.of(
        context,
      ).formatMediumDate(record.completedAt.toLocal()),
      '$count ${count == 1 ? 'repetition' : 'repetitions'}'
          '${record.endedEarly ? ', ended early' : ''}',
    ].join('\n');
    final String title = record.report == null
        ? record.routineName
        : exerciseName(record.report!.exerciseId);
    final double? score = record.overallScore;
    return Semantics(
      container: true,
      button: true,
      label:
          '$title. ${detail.replaceAll('\n', '. ')}. '
          '${score == null ? 'No score' : 'Score ${score.round()}'}',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.chip),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(title, style: text.titleMedium),
                      const SizedBox(height: 2),
                      Text(detail, style: text.bodyMedium),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                if (score != null)
                  Text('${score.round()}', style: text.headlineSmall),
                const SizedBox(width: 8),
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
