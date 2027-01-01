import 'dart:async';

import 'package:flutter/material.dart';

import '../Manage/record_filter.dart' show FilterOption, showFilterSheet;
import '../motion_coach/motion_progress_screen.dart';
import '../motion_coach/motion_report_launcher.dart';
import '../motion_coach/motion_session_history.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/edge_text_button.dart';
import '../widgets/empty_state.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';
import 'practice_calendar.dart';
import 'recovery_data.dart';

/// The History view: a calendar of practice days, then every completed session
/// under its day. A filter beside the first day limits the list to one kind of
/// practice.
///
/// One lazy list holds the days and the rows, so the cost of the view does
/// not grow with the length of the history.
class RecoveryHistoryView extends StatefulWidget {
  final RecoverySnapshot data;
  final MotionSessionHistory motionHistory;
  final ValueChanged<HistoryEntry> onDelete;

  /// Adds a session that was done away from the app.
  final VoidCallback onLog;
  final VoidCallback onShowPlan;

  const RecoveryHistoryView({
    super.key,
    required this.data,
    required this.motionHistory,
    required this.onDelete,
    required this.onLog,
    required this.onShowPlan,
  });

  @override
  State<RecoveryHistoryView> createState() => _RecoveryHistoryViewState();
}

class _RecoveryHistoryViewState extends State<RecoveryHistoryView> {
  /// The kind to show, or null for all of them.
  HistoryGroup? _group;

  /// Sessions of each kind that the history has.
  late Map<HistoryGroup, int> _counts;

  /// Each day, followed by its sessions.
  late List<Object> _items;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(RecoveryHistoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) _read();
  }

  void _read() {
    final counts = <HistoryGroup, int>{};
    for (final entry in widget.data.entries) {
      counts.update(entry.kind.group, (count) => count + 1, ifAbsent: () => 1);
    }
    _counts = counts;
    // The last session of the kind can have been removed.
    if (!counts.containsKey(_group)) _group = null;
    _items = [
      for (final day in HistoryDay.group(
        widget.data.entries.where(
          (entry) => _group == null || entry.kind.group == _group,
        ),
      )) ...[day, ...day.entries],
    ];
  }

  Future<void> _chooseGroup() async {
    final chosen = await showFilterSheet<HistoryGroup?>(
      context,
      title: 'Activity type',
      selected: _group,
      options: [
        FilterOption(
          null,
          _allLabel,
          detail: _activityCount(widget.data.entries.length),
        ),
        for (final group in HistoryGroup.values)
          if (_counts[group] case final count?)
            FilterOption(group, group.label, detail: _activityCount(count)),
      ],
    );
    if (chosen == null || !mounted) return;
    _show(chosen.value);
  }

  void _show(HistoryGroup? group) => setState(() {
    _group = group;
    _read();
  });

  static const String _allLabel = 'All activities';

  /// The number of rows. A session of the weekly goal can stand for several
  /// exercises, so the rows have a word of their own.
  static String _activityCount(int count) =>
      counted(count, 'activity', 'activities');

  void _openResults() {
    HapticUtils.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MotionProgressScreen(history: widget.motionHistory),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context).copyWith(top: 0);
    return PageScroll.slivers(
      key: const PageStorageKey('recovery-history-scroll'),
      physics: const BouncingScrollPhysics(),
      slivers: [
        const FloatingTabsInset(),
        SliverPadding(
          padding: padding.copyWith(bottom: 0),
          sliver: SliverToBoxAdapter(
            child: _items.isEmpty ? _empty() : _overview(),
          ),
        ),
        SliverPadding(
          padding: padding,
          sliver: SliverList.builder(
            itemCount: _items.length + (_group == null ? 0 : 1),
            itemBuilder: (context, index) => switch (_items.elementAtOrNull(
              index,
            )) {
              final HistoryDay day => _dayHeading(day, isFirst: index == 0),
              final HistoryEntry entry => _HistoryRow(
                entry: entry,
                result: entry.kind.isMeasured
                    ? widget.motionHistory.byId(entry.id)
                    : null,
                showDivider: _items.elementAtOrNull(index + 1) is HistoryEntry,
                onDelete: () => widget.onDelete(entry),
              ),
              // A person can forget that a filter leaves something out.
              _ => Padding(
                padding: const EdgeInsets.only(top: AppSpace.s6),
                child: ModernButton(
                  text: 'Show all activities',
                  isOutlined: true,
                  onPressed: () => _show(null),
                ),
              ),
            },
          ),
        ),
      ],
    );
  }

  Widget _empty() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      EmptyState(
        title: 'No completed sessions yet',
        body:
            'Your completed exercises and practice sessions will appear here. '
            'You can also log other activities, such as a walk or exercise '
            'class.',
        actionLabel: 'Choose a session',
        onAction: widget.onShowPlan,
      ),
      const SizedBox(height: AppSpace.s2),
      TextActionButton(text: logActivityLabel, onPressed: widget.onLog),
    ],
  );

  /// The calendar and, with a filter, how much of the history it leaves.
  Widget _overview() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PracticeCalendar(
        weeks: widget.data.weeks,
        today: widget.data.today,
        onOpenResults: _counts.containsKey(HistoryGroup.motionCoach)
            ? _openResults
            : null,
      ),
      if (_group case final group?)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.s3),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.s3,
            children: [
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  _activityCount(_counts[group] ?? 0),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              _filterButton(),
            ],
          ),
        ),
    ],
  );

  Widget _filterButton() {
    final label = _group?.label ?? _allLabel;
    return EdgeTextButton(
      text: label,
      semanticLabel: 'Activity type, $label',
      trailingIcon: AppIcons.down,
      onPressed: () => unawaited(_chooseGroup()),
    );
  }

  /// The filter stands beside the first day while everything is in view. With one
  /// chosen it keeps its place, and the number of activities takes that of the
  /// day.
  Widget _dayHeading(HistoryDay day, {required bool isFirst}) {
    final heading = SectionHeading(title: dayLabel(day.day, widget.data.today));
    final hasFilter = isFirst && _group == null && _counts.length > 1;
    return Padding(
      padding: EdgeInsets.only(
        top: hasFilter
            ? AppSpace.s3
            : isFirst && _group != null
            ? AppSpace.s2
            : AppSpace.s6,
        bottom: hasFilter ? 0 : AppSpace.s1,
      ),
      child: hasFilter
          ? AdaptiveRow(
              stackedGap: 0,
              trailing: _filterButton(),
              child: heading,
            )
          : heading,
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final HistoryEntry entry;

  /// The saved Motion Coach result of this session, when the device has it. The
  /// row then opens it.
  final MotionSessionRecord? result;
  final bool showDivider;
  final VoidCallback onDelete;

  const _HistoryRow({
    required this.entry,
    required this.result,
    required this.showDivider,
    required this.onDelete,
  });

  void _openResult(BuildContext context, MotionSessionRecord record) {
    HapticUtils.selectionClick();
    unawaited(openStoredSession(context, record));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final record = result;
    final time = historyTime(
      entry.completedAt,
      is24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final words = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s3),
      child: Row(
        children: [
          if (!usesLargeText(context)) ...[
            ExcludeSemantics(
              child: Icon(
                entry.kind.icon,
                size: scaledIconSize(context, 24),
                color: entry.kind.colorOf(colors),
              ),
            ),
            const SizedBox(width: AppSpace.s4),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WholeWordText(entry.title, style: textTheme.titleSmall),
                const SizedBox(height: AppSpace.hair),
                FactsLine([
                  (null, entry.kind.label),
                  if (time != null) (AppIcons.clock, time),
                ]),
                if (record != null) const _ResultLink(),
              ],
            ),
          ),
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        border: showDivider
            ? Border(bottom: BorderSide(color: colors.divider))
            : null,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Row(
          children: [
            Expanded(
              child: record == null
                  ? MergeSemantics(child: words)
                  : Semantics(
                      container: true,
                      button: true,
                      label: [
                        'View results for ${entry.title}',
                        entry.kind.label,
                        ?time,
                      ].join(', '),
                      excludeSemantics: true,
                      onTap: () => _openResult(context, record),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(
                            AppRadius.control,
                          ),
                          onTap: () => _openResult(context, record),
                          child: words,
                        ),
                      ),
                    ),
            ),
            PopupMenuButton<VoidCallback>(
              tooltip: 'Options for ${entry.title}',
              icon: Icon(
                AppIcons.more,
                size: scaledIconSize(context, 24),
                color: colors.textSecondary,
              ),
              constraints: const BoxConstraints(minWidth: 220),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  padding: AppSpace.menuItem,
                  value: onDelete,
                  height: AppSpace.control,
                  child: Text(
                    'Remove from history',
                    style: textTheme.bodyLarge?.copyWith(color: colors.error),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Says that a tap on the row opens its Motion Coach result.
class _ResultLink extends StatelessWidget {
  const _ResultLink();

  @override
  Widget build(BuildContext context) {
    final color = context.colors.primary;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s1),
      child: Row(
        children: [
          Flexible(
            child: Text(
              'View results',
              textScaler: buttonTextScaler(context),
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(color: color),
            ),
          ),
          if (!usesLargeText(context)) ...[
            const SizedBox(width: AppSpace.s1),
            Icon(
              AppIcons.forward,
              size: scaledIconSize(context, 16),
              color: color,
            ),
          ],
        ],
      ),
    );
  }
}
