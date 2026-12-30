import 'dart:async';

import 'package:flutter/material.dart';

import '../Manage/record_filter.dart';
import '../motion_coach/motion_progress_screen.dart';
import '../motion_coach/motion_report_launcher.dart';
import '../motion_coach/motion_session_history.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/empty_state.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart' show buttonTextScaler;
import 'practice_calendar.dart';
import 'recovery_data.dart';

/// The History view: a calendar of practice days, then every completed session
/// under its day. A filter limits the list to one kind of practice.
///
/// One lazy list holds the days and the rows, so the cost of the view does
/// not grow with the length of the history.
class RecoveryHistoryView extends StatefulWidget {
  final RecoverySnapshot data;
  final MotionSessionHistory motionHistory;
  final ValueChanged<HistoryEntry> onDelete;
  final VoidCallback onShowPlan;

  const RecoveryHistoryView({
    super.key,
    required this.data,
    required this.motionHistory,
    required this.onDelete,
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
      title: 'Filter by type',
      selected: _group,
      options: [
        FilterOption(
          null,
          'All practice',
          detail: _entryCount(widget.data.entries.length),
        ),
        for (final group in HistoryGroup.values)
          if (_counts[group] case final count?)
            FilterOption(group, group.label, detail: _entryCount(count)),
      ],
    );
    if (chosen == null || !mounted) return;
    _show(chosen.value);
  }

  void _show(HistoryGroup? group) => setState(() {
    _group = group;
    _read();
  });

  /// The number of rows. A session of the weekly goal can stand for several
  /// exercises, so the rows have a word of their own.
  static String _entryCount(int count) =>
      count == 1 ? '1 entry' : '$count entries';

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
            child: _items.isEmpty
                ? EmptyState(
                    title: 'No completed sessions yet',
                    body:
                        'Exercises, routines, and videos will appear here '
                        'after you complete them. You can also log a walk or a '
                        'class.',
                    actionLabel: 'Choose a session',
                    onAction: widget.onShowPlan,
                  )
                : _header(context),
          ),
        ),
        SliverPadding(
          padding: padding,
          sliver: SliverList.builder(
            itemCount: _items.length,
            itemBuilder: (context, index) => switch (_items[index]) {
              final HistoryDay day => Padding(
                padding: const EdgeInsets.only(
                  top: AppSpace.s6,
                  bottom: AppSpace.s1,
                ),
                child: SectionHeading(
                  title: dayLabel(day.day, widget.data.today),
                ),
              ),
              final HistoryEntry entry => _HistoryRow(
                entry: entry,
                result: entry.kind.isMeasured
                    ? widget.motionHistory.byId(entry.id)
                    : null,
                showDivider: _items.elementAtOrNull(index + 1) is HistoryEntry,
                onDelete: () => widget.onDelete(entry),
              ),
              _ => const SizedBox.shrink(),
            },
          ),
        ),
      ],
    );
  }

  Widget _header(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PracticeCalendar(weeks: widget.data.weeks, today: widget.data.today),
      if (_counts.length > 1) ...[
        const SizedBox(height: AppSpace.section),
        FilterField(
          label: 'Type',
          value: _group?.label ?? 'All practice',
          isActive: _group != null,
          onTap: _chooseGroup,
        ),
        if (_group case final group?)
          FilteredCount(
            _entryCount(_counts[group] ?? 0),
            onClear: () => _show(null),
          ),
      ],
      if (_counts.containsKey(HistoryGroup.motionCoach) &&
          (_group == null || _group == HistoryGroup.motionCoach)) ...[
        const SizedBox(height: AppSpace.tight),
        GroupedSection(
          children: [
            GroupedRow(
              icon: AppIcons.trend,
              iconColor: context.colors.movement,
              title: 'Motion Coach results',
              subtitle: 'Reports for each exercise',
              onTap: () {
                HapticUtils.lightImpact();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        MotionProgressScreen(history: widget.motionHistory),
                  ),
                );
              },
            ),
          ],
        ),
      ],
    ],
  );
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
    final facts = [
      entry.kind.label,
      ?historyTime(
        entry.completedAt,
        is24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
      ),
    ];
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
                MetadataLine(facts),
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
                        ...facts,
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
