import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'drawn_check.dart';
import 'home_clock.dart';

/// The day as one line from top to bottom: doses, logged symptoms, and
/// practice in time order, with a mark where the day is now.
///
/// It sits on the canvas with no card, so the hero above stays the loudest
/// thing on the page.
class TodayTimeline extends StatefulWidget {
  final TodayPlan plan;
  final DateTime now;
  final ValueChanged<PlannedDose> onTake;
  final ValueChanged<PlannedDose> onOpenDose;
  final VoidCallback onOpenSymptoms;
  final VoidCallback onOpenPractice;

  const TodayTimeline({
    super.key,
    required this.plan,
    required this.now,
    required this.onTake,
    required this.onOpenDose,
    required this.onOpenSymptoms,
    required this.onOpenPractice,
  });

  @override
  State<TodayTimeline> createState() => _TodayTimelineState();
}

class _TodayTimelineState extends State<TodayTimeline> {
  /// Finished lines fold into one when there are more of them than this.
  static const int _maxFinished = 4;

  /// How many leading lines are folded. It is set when the day first shows
  /// and does not grow after that, so a dose the person has just taken
  /// stays in view.
  late int _folded = _initialFold();

  static int _finishedCount(List<TimelineItem> items) {
    final firstOpen = items.indexWhere((item) => item.dose?.isOpen ?? false);
    return firstOpen < 0 ? items.length : firstOpen;
  }

  int _initialFold() {
    final finished = _finishedCount(widget.plan.timelineAt(widget.now));
    // The last finished line stays visible as the anchor of the present.
    return finished > _maxFinished ? finished - 1 : 0;
  }

  @override
  void didUpdateWidget(TodayTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plan.day != widget.plan.day) _folded = _initialFold();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.plan.timelineAt(widget.now);
    if (items.isEmpty) return const _EmptyDay();

    // An undone dose must not disappear into the fold.
    final folded = math.min(_folded, _finishedCount(items));
    final visible = items.sublist(folded);

    // The present sits above the first line that is still to come.
    final upcoming = visible.indexWhere((item) {
      final at = item.at;
      return at == null || at.isAfter(widget.now);
    });
    final nowIndex = upcoming > 0 || (upcoming == 0 && folded > 0)
        ? upcoming
        : -1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (folded > 0)
          _FoldedRow(
            count: folded,
            onPressed: () => setState(() => _folded = 0),
          ),
        for (var i = 0; i < visible.length; i++) ...[
          if (i == nowIndex) const _NowMark(),
          _row(
            visible[i],
            isFirst: i == 0 && folded == 0,
            isLast: i == visible.length - 1,
          ),
        ],
      ],
    );
  }

  Widget _row(
    TimelineItem item, {
    required bool isFirst,
    required bool isLast,
  }) {
    final at = item.at;
    final time = at == null ? null : clockTime(context, at);
    if (item.dose case final dose?) {
      return _DoseRow(
        key: ValueKey('dose ${dose.scheduleId} ${dose.slot ?? dose.key}'),
        dose: dose,
        phase: dose.phaseAt(widget.now),
        time: time,
        isFirst: isFirst,
        isLast: isLast,
        onTake: () => widget.onTake(dose),
        onOpen: () => widget.onOpenDose(dose),
      );
    }
    final colors = context.colors;
    if (item.symptom case final symptom?) {
      return _Line(
        time: time,
        isFirst: isFirst,
        isLast: isLast,
        node: _GlyphNode(icon: AppIcons.symptom, color: colors.symptom),
        title: symptom.symptom,
        status: symptom.severity.isEmpty
            ? 'Symptom logged'
            : 'Symptom, ${symptom.severity.toLowerCase()}',
        onTap: widget.onOpenSymptoms,
      );
    }
    final session = item.practice!;
    // The stored title of a camera session starts with the feature name,
    // which the second line gives instead.
    const coachPrefix = 'Motion coach: ';
    final withCoach = session.title.startsWith(coachPrefix);
    final title = withCoach
        ? session.title.substring(coachPrefix.length)
        : session.title;
    return _Line(
      time: time,
      isFirst: isFirst,
      isLast: isLast,
      node: _GlyphNode(
        icon: session.isSpeech ? AppIcons.speech : AppIcons.movement,
        color: session.isSpeech ? colors.speech : colors.movement,
      ),
      title: title.isEmpty
          ? (session.isSpeech ? 'Speech session' : 'Movement session')
          : title,
      status: withCoach
          ? 'Practice with the motion coach'
          : session.isSpeech
          ? 'Speech practice'
          : 'Movement practice',
      onTap: widget.onOpenPractice,
    );
  }
}

class _DoseRow extends StatelessWidget {
  final PlannedDose dose;
  final DosePhase phase;
  final String? time;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onTake;
  final VoidCallback onOpen;

  const _DoseRow({
    super.key,
    required this.dose,
    required this.phase,
    required this.time,
    required this.isFirst,
    required this.isLast,
    required this.onTake,
    required this.onOpen,
  });

  String? _status(BuildContext context) {
    switch (phase) {
      case DosePhase.taken:
        final takenAt = dose.record?.takenAt;
        // A dose without a set time already shows when it was taken.
        if (takenAt == null || dose.slot == null) return 'Taken';
        return 'Taken at ${clockTime(context, takenAt)}';
      case DosePhase.skipped:
        return 'Skipped';
      case DosePhase.overdue:
        return 'Not recorded yet';
      case DosePhase.due:
        return 'Due';
      case DosePhase.later:
        return dose.details.isEmpty ? null : dose.details;
      case DosePhase.anytime:
        return 'Any time today';
    }
  }

  @override
  Widget build(BuildContext context) {
    final canTake =
        phase == DosePhase.due ||
        phase == DosePhase.overdue ||
        phase == DosePhase.anytime;
    return _Line(
      time: time,
      isFirst: isFirst,
      isLast: isLast,
      node: _DoseNode(phase: phase),
      title: dose.name,
      status: _status(context),
      quiet: phase == DosePhase.later || phase == DosePhase.skipped,
      onTap: onOpen,
      trailing: canTake
          ? Semantics(
              label: 'Mark ${dose.name} as taken',
              button: true,
              onTap: onTake,
              child: ExcludeSemantics(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: context.colors.primary.withValues(
                      alpha: context.isDarkMode ? 0.24 : 0.12,
                    ),
                    foregroundColor: context.isDarkMode
                        ? context.colors.primaryLight
                        : context.colors.primaryDark,
                    minimumSize: const Size(80, 52),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  onPressed: onTake,
                  child: const Text('Take'),
                ),
              ),
            )
          : null,
    );
  }
}

/// Width of the column that holds the rail and its marks.
const double _railWidth = 30;

/// Distance from the top of a line to the center of its mark.
const double _nodeCenter = 31;

/// Width of the time column. A 12-hour time such as "12:30 PM" fits.
const double _timeWidth = 76;

/// Past this text size the time moves above the title, so the title keeps
/// the width.
bool _isStacked(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 13;

/// One line of the day: the time, the rail with a mark, and the content.
class _Line extends StatelessWidget {
  final String? time;
  final Widget node;
  final String title;
  final String? status;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool isFirst;
  final bool isLast;
  final bool quiet;

  const _Line({
    required this.time,
    required this.node,
    required this.title,
    required this.isFirst,
    required this.isLast,
    this.status,
    this.trailing,
    this.onTap,
    this.quiet = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final stacked = _isStacked(context);
    final timeText = time == null
        ? null
        : Text(
            time!,
            style: textTheme.bodyMedium?.copyWith(
              color: colors.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (stacked && timeText != null) timeText,
        Text(
          title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: textTheme.bodyLarge?.copyWith(
            fontWeight: quiet ? FontWeight.w500 : FontWeight.w600,
            color: quiet ? colors.textSecondary : colors.textPrimary,
          ),
        ),
        if (status != null)
          Text(
            status!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(
              color: colors.textSecondary,
              fontSize: 15,
            ),
          ),
        // At large text the button takes its own line below the words.
        if (stacked && trailing != null) ...[
          const SizedBox(height: 10),
          trailing!,
        ],
      ],
    );

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.chip),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Stack(
          children: [
            Positioned(
              left: stacked ? 0 : _timeWidth,
              top: isFirst ? _nodeCenter : 0,
              bottom: isLast ? null : 0,
              height: isLast ? (isFirst ? 0 : _nodeCenter) : null,
              width: _railWidth,
              child: Center(
                child: ColoredBox(
                  color: colors.border.withValues(alpha: 0.38),
                  child: const SizedBox(width: 2, height: double.infinity),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!stacked)
                  SizedBox(
                    width: _timeWidth,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: timeText,
                    ),
                  ),
                SizedBox(
                  width: _railWidth,
                  height: _nodeCenter * 2,
                  child: Center(child: node),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      // One line of text centers on its mark.
                      top: status == null && !stacked ? 19 : 9,
                      bottom: 10,
                    ),
                    child: body,
                  ),
                ),
                if (!stacked && trailing != null) ...[
                  const SizedBox(width: 12),
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: trailing,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The mark of a dose. Each phase has its own shape, so the state reads
/// without color.
class _DoseNode extends StatefulWidget {
  final DosePhase phase;

  const _DoseNode({required this.phase});

  @override
  State<_DoseNode> createState() => _DoseNodeState();
}

class _DoseNodeState extends State<_DoseNode> {
  /// True once the dose became taken while on screen. The check then draws
  /// itself, and a dose taken earlier shows a finished check.
  bool _justTaken = false;

  @override
  void didUpdateWidget(_DoseNode oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) {
      _justTaken = widget.phase == DosePhase.taken;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // The canvas color hides the rail behind a hollow mark.
    Widget ring(
      Color color,
      double width, {
      double size = 24,
      IconData? icon,
    }) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.background,
        border: Border.all(color: color, width: width),
      ),
      child: icon == null ? null : Icon(icon, size: size * 0.52, color: color),
    );

    return switch (widget.phase) {
      DosePhase.taken => DrawnCheck(
        size: 26,
        fill: colors.primary,
        mark: colors.textOnPrimary,
        animate: _justTaken,
      ),
      DosePhase.skipped => ring(colors.border, 1.6, icon: AppIcons.remove),
      DosePhase.overdue => ring(colors.primary, 6),
      DosePhase.due => ring(colors.primary, 6),
      DosePhase.anytime => ring(colors.primary, 2.4),
      DosePhase.later => ring(colors.border, 1.8, size: 16),
    };
  }
}

/// The mark of a record that is not a dose.
class _GlyphNode extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _GlyphNode({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) => Container(
    width: 30,
    height: 30,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: context.colors.background,
    ),
    child: Icon(icon, size: 22, color: color),
  );
}

/// Marks the present between what happened and what is still to come.
class _NowMark extends StatelessWidget {
  const _NowMark();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final stacked = _isStacked(context);
    final label = Text(
      'Now',
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: context.isDarkMode ? colors.primaryLight : colors.primaryDark,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          if (!stacked) SizedBox(width: _timeWidth, child: label),
          SizedBox(
            width: _railWidth,
            child: Center(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.primary,
                ),
              ),
            ),
          ),
          if (stacked) ...[const SizedBox(width: 12), label],
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              height: 1.5,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colors.primary.withValues(alpha: 0.5),
                    colors.primary.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FoldedRow extends StatelessWidget {
  final int count;
  final VoidCallback onPressed;

  const _FoldedRow({required this.count, required this.onPressed});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: EdgeInsets.only(
        left: _isStacked(context) ? _railWidth : _timeWidth + _railWidth,
      ),
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(64, 52),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        onPressed: onPressed,
        child: Text('Show $count earlier today'),
      ),
    ),
  );
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay();

  @override
  Widget build(BuildContext context) => Text(
    'Your doses, symptoms, and practice will line up here through the day.',
    style: Theme.of(
      context,
    ).textTheme.bodyLarge?.copyWith(color: context.colors.textSecondary),
  );
}
