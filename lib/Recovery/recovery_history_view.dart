import 'dart:async';

import 'package:flutter/material.dart';

import '../motion_coach/motion_report_launcher.dart';
import '../motion_coach/motion_session_history.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/empty_state.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/modern_button.dart';
import '../widgets/weekly_goal.dart' show sessionCount;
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

    return PageScroll.slivers(
      key: const PageStorageKey('recovery-history-scroll'),
      physics: const BouncingScrollPhysics(),
      slivers: [
        const FloatingTabsInset(),
        SliverPadding(
          padding: padding.copyWith(bottom: 0),
          sliver: SliverToBoxAdapter(
            child: items.isEmpty
                ? EmptyState(
                    title: 'No completed sessions yet',
                    body:
                        'Your movement, speech, and Motion Coach sessions will '
                        'appear here after you complete them.',
                    actionLabel: 'Browse sessions',
                    onAction: onShowPlan,
                  )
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
        ? logMonthNames[date.month - 1]
        : '${logMonthNames[date.month - 1]} ${date.year}';
    return Padding(
      padding: const EdgeInsets.only(
        top: AppSpace.section,
        bottom: AppSpace.s1,
      ),
      child: MergeSemantics(
        child: Semantics(
          header: true,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: AppSpace.s3,
            children: [
              Text(name, style: textTheme.titleLarge),
              Text(sessionCount(count), style: textTheme.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final HistoryEntry entry;

  /// The saved Motion Coach result of this session, when the device has it.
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
    final large = usesLargeText(context);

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
            if (!large) ...[
              Icon(
                entry.kind.icon,
                size: scaledIconSize(context, 24),
                color: entry.kind.colorOf(colors),
                semanticLabel: entry.kind.label,
              ),
              const SizedBox(width: AppSpace.s4),
            ],
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.s3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.title, style: textTheme.titleSmall),
                    const SizedBox(height: 2),
                    MetadataLine([
                      // Stands in for the icon, which large text replaces.
                      if (large) entry.kind.label,
                      formatHistoryTime(
                        entry.completedAt,
                        DateTime.now(),
                        is24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
                      ),
                    ]),
                    if (result case final record?)
                      _ResultButton(
                        title: entry.title,
                        onPressed: () => _openResult(context, record),
                      ),
                  ],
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

/// Opens the saved result of a Motion Coach session. Its label lines up with
/// the title above it.
class _ResultButton extends StatelessWidget {
  final String title;
  final VoidCallback onPressed;

  const _ResultButton({required this.title, required this.onPressed});

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
    ),
    child: Text(
      'View results',
      semanticsLabel: 'View results for $title',
      textScaler: buttonTextScaler(context),
    ),
  );
}
