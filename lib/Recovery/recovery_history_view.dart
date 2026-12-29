import 'package:flutter/material.dart';

import '../motion_coach/motion_routine_results_screen.dart';
import '../motion_coach/motion_session_history.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/modern_button.dart';
import 'practice_calendar.dart';
import 'recovery_data.dart';

/// The History view: a calendar of practice days, then every completed
/// session under the month it belongs to.
///
/// One lazy list holds the months and the rows, so the cost of the view does
/// not grow with the length of the history.
class RecoveryHistoryView extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final padding = pagePadding(context).copyWith(top: 0);
    // The rows of all months in order, each month led by its heading.
    final items = <Object>[
      for (final month in data.months) ...[month, ...month.entries],
    ];

    return CustomScrollView(
      key: const PageStorageKey('recovery-history-scroll'),
      physics: const BouncingScrollPhysics(),
      slivers: [
        const FloatingTabsInset(),
        SliverPadding(
          padding: padding.copyWith(bottom: 0),
          sliver: SliverToBoxAdapter(
            child: items.isEmpty
                ? _EmptyHistory(onShowPlan: onShowPlan)
                : PracticeCalendar(
                    sessionsByDay: data.sessionsByDay,
                    today: data.today,
                  ),
          ),
        ),
        SliverPadding(
          padding: padding,
          sliver: SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, index) => switch (items[index]) {
              final HistoryMonth month => _MonthHeading(month: month),
              final HistoryEntry entry => _HistoryRow(
                entry: entry,
                result: entry.kind == PracticeKind.motionCoach
                    ? motionHistory.byId(entry.id)
                    : null,
                showDivider: items.elementAtOrNull(index + 1) is HistoryEntry,
                onDelete: () => onDelete(entry),
              ),
              _ => const SizedBox.shrink(),
            },
          ),
        ),
      ],
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  final VoidCallback onShowPlan;

  const _EmptyHistory({required this.onShowPlan});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Semantics(
          header: true,
          child: Text(
            'Your first session goes here',
            style: textTheme.headlineMedium,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Finish a session and this page keeps the date, so you can look '
          'back on your practice.',
          style: textTheme.bodyLarge?.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
        const SizedBox(height: 28),
        ModernButton(text: 'Choose a session', onPressed: onShowPlan),
      ],
    );
  }
}

class _MonthHeading extends StatelessWidget {
  final HistoryMonth month;

  const _MonthHeading({required this.month});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final count = month.entries.length;
    final date = month.month;
    final name = date == null
        ? 'Date unavailable'
        : date.year == DateTime.now().year
        ? monthNames[date.month - 1]
        : '${monthNames[date.month - 1]} ${date.year}';
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.section, bottom: 6),
      child: MergeSemantics(
        child: Semantics(
          header: true,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            children: [
              Text(name, style: textTheme.headlineSmall),
              Text(
                '$count ${count == 1 ? 'session' : 'sessions'}',
                style: textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final HistoryEntry entry;

  /// The saved motion coach result of this session, when the device has it.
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
    HapticUtils.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MotionRoutineResultsScreen(
          title: record.routineName,
          record: record,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.7;

    return DecoratedBox(
      decoration: BoxDecoration(
        border: showDivider
            ? Border(bottom: BorderSide(color: colors.divider))
            : null,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 76),
        child: Row(
          children: [
            if (!large) ...[
              Icon(
                entry.kind.icon,
                size: scaledIconSize(context, 24),
                color: entry.kind.colorOf(colors),
                semanticLabel: entry.kind.label,
              ),
              const SizedBox(width: 18),
            ],
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.title, style: textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      formatHistoryTime(entry.completedAt),
                      style: textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
            if (result case final record?)
              IconButton(
                tooltip: 'View result for ${entry.title}',
                onPressed: () => _openResult(context, record),
                icon: Icon(AppIcons.trend, color: colors.primary),
              ),
            PopupMenuButton<VoidCallback>(
              tooltip: 'Options for ${entry.title}',
              icon: Icon(AppIcons.more, color: colors.textTertiary),
              constraints: const BoxConstraints(minWidth: 220),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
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
