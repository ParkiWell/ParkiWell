import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../Manage/saved_symptom.dart' show Severity, splitSymptom;
import '../motion_coach/motion_exercise_catalog.dart' show motionSessionTitle;
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/modern_button.dart' show TextActionButton, buttonTextScaler;
import 'dose_words.dart';
import 'drawn_check.dart';
import 'keeps_height.dart';

/// The day as one line from top to bottom: doses, logged symptoms, and
/// practice in time order, with a mark where the day is now.
///
/// It sits on the canvas with no card, so the hero above stays the loudest
/// thing on the page.
class TodayTimeline extends StatefulWidget {
  final TodayPlan plan;
  final DateTime now;

  /// Doses that the card above asks about, by [PlannedDose.key]. They are in the
  /// list without a button of their own.
  final Set<String> onCard;

  /// True after an answer, until the person leaves the page. Each line then
  /// keeps its place, and one that loses its button keeps its height.
  final bool keepsHeight;
  final ValueChanged<PlannedDose> onTake;
  final ValueChanged<PlannedDose> onOpenDose;
  final VoidCallback onOpenSymptoms;
  final ValueChanged<PracticeMoment> onOpenSession;

  const TodayTimeline({
    super.key,
    required this.plan,
    required this.now,
    required this.onTake,
    required this.onOpenDose,
    required this.onOpenSymptoms,
    required this.onOpenSession,
    this.onCard = const {},
    this.keepsHeight = false,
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

  /// The medications whose dose without a set time was open when the page last
  /// had its usual layout. A record gives the dose a time, and its line would
  /// jump there under the finger that has just answered.
  final Set<String> _untimed = {};

  List<TimelineItem> _items() {
    if (!widget.keepsHeight) _untimed.clear();
    for (final dose in widget.plan.doses) {
      if (dose.isOpen && dose.slot == null) _untimed.add(dose.scheduleId);
    }
    return widget.plan.timelineAt(widget.now, stayLast: _untimed);
  }

  int _initialFold() {
    final finished = _finishedCount(_items());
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
    final items = _items();
    if (items.isEmpty) return const _EmptyDay();

    // A dose without a set time has no key that a record leaves alone. Its
    // number among such doses serves, because the lines keep their order.
    var untimed = 0;
    final keys = [
      for (final (index, item) in items.indexed)
        if (item.dose case final dose?)
          '${dose.scheduleId} ${dose.slot ?? untimed++}'
        else
          index,
    ];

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
            key: ValueKey(keys[folded + i]),
            isFirst: i == 0 && folded == 0,
            isLast: i == visible.length - 1,
          ),
        ],
      ],
    );
  }

  Widget _row(
    TimelineItem item, {
    required Key key,
    required bool isFirst,
    required bool isLast,
  }) {
    final at = item.at;
    final time = at == null ? null : clockTime(context, at);
    if (item.dose case final dose?) {
      return KeepsHeight(
        key: key,
        isOn: widget.keepsHeight,
        child: _DoseRow(
          dose: dose,
          now: widget.now,
          time: time,
          isFirst: isFirst,
          isLast: isLast,
          onTake: widget.onCard.contains(dose.key)
              ? null
              : () => widget.onTake(dose),
          onOpen: () => widget.onOpenDose(dose),
        ),
      );
    }
    final colors = context.colors;
    if (item.symptom case final symptom?) {
      return _Line(
        time: time,
        isFirst: isFirst,
        isLast: isLast,
        node: _GlyphNode(icon: AppIcons.symptom, color: colors.symptom),
        // The note stays in the symptom history.
        title: splitSymptom(symptom.symptom).symptom ?? symptom.symptom,
        facts: [
          'Symptom',
          if (symptom.severity.isNotEmpty)
            Severity.parse(symptom.severity)?.label ?? symptom.severity,
        ],
        onTap: widget.onOpenSymptoms,
      );
    }
    final session = item.practice!;
    final title = motionSessionTitle(session.title);
    final kind = session.isSpeech ? 'Speech session' : 'Movement session';
    return _Line(
      time: time,
      isFirst: isFirst,
      isLast: isLast,
      node: _GlyphNode(
        icon: session.isSpeech ? AppIcons.speech : AppIcons.movement,
        color: session.isSpeech ? colors.speech : colors.movement,
      ),
      title: title.isEmpty ? kind : title,
      facts: [
        if (session.isMotionCoach)
          'Motion Coach session'
        else if (title.isNotEmpty)
          kind,
      ],
      onTap: () => widget.onOpenSession(session),
    );
  }
}

class _DoseRow extends StatelessWidget {
  final PlannedDose dose;
  final DateTime now;
  final String? time;
  final bool isFirst;
  final bool isLast;

  /// Null while the card above has the button for this dose.
  final VoidCallback? onTake;
  final VoidCallback onOpen;

  const _DoseRow({
    required this.dose,
    required this.now,
    required this.time,
    required this.isFirst,
    required this.isLast,
    required this.onTake,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final phase = dose.phaseAt(now);
    final slot = dose.slot;
    final canTake =
        onTake != null &&
        (phase == DosePhase.due ||
            phase == DosePhase.overdue ||
            phase == DosePhase.anytime);
    return _Line(
      time: time,
      isFirst: isFirst,
      isLast: isLast,
      node: _DoseNode(phase: phase),
      title: dose.name,
      facts: [
        if (slot != null && !DateUtils.isSameDay(slot, now)) 'Yesterday',
        if (phase == DosePhase.anytime) 'Any time today',
        doseStatus(context, dose, now),
        if (dose.isOpen && dose.details.isNotEmpty) dose.details,
      ],
      quiet: phase == DosePhase.later || phase == DosePhase.skipped,
      hint: 'Opens the options for this dose',
      onTap: onOpen,
      action: !canTake
          ? null
          : Semantics(
              label: 'Mark ${dose.name} as taken',
              button: true,
              onTap: onTake,
              child: ExcludeSemantics(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primaryTint,
                    foregroundColor: colors.onPrimaryTint,
                    side: MediaQuery.highContrastOf(context)
                        ? BorderSide(
                            color: colors.border,
                            width: AppEdge.strong,
                          )
                        : null,
                    minimumSize: const Size(64, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.card,
                      vertical: AppSpace.s2,
                    ),
                  ),
                  onPressed: onTake,
                  child: Text(
                    'Mark as taken',
                    textScaler: buttonTextScaler(context),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Width of the column that holds the rail and its marks.
const double _railWidth = 30;

/// Distance from the top of a line to the center of its mark.
const double _nodeCenter = 24;

/// Width of the time column. A 12-hour time such as "12:30 PM" fits, up to
/// the text size where the time moves above the title.
double _timeWidth(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(8.2) * 10;

/// One line of the day: the time, the rail with a mark, and the content. With
/// large text the mark and the time stand above the content, which then has the
/// full width.
class _Line extends StatelessWidget {
  final String? time;
  final Widget node;
  final String title;
  final List<String> facts;
  final Widget? action;
  final VoidCallback onTap;

  /// Says to a screen reader what a tap does.
  final String? hint;
  final bool isFirst;
  final bool isLast;
  final bool quiet;

  const _Line({
    required this.time,
    required this.node,
    required this.title,
    required this.facts,
    required this.isFirst,
    required this.isLast,
    required this.onTap,
    this.action,
    this.hint,
    this.quiet = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final timeText = time == null
        ? null
        : Text(
            time!,
            style: textTheme.bodyMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WholeWordText(
          title,
          style: textTheme.titleSmall?.copyWith(
            color: quiet ? colors.textSecondary : null,
          ),
        ),
        if (facts.isNotEmpty) MetadataLine(facts),
        // The button stands below the words, so a long medication name keeps
        // the width of the line.
        if (action != null) ...[const SizedBox(height: AppSpace.s2), action!],
      ],
    );

    if (usesLargeText(context)) {
      return _button(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.s3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (timeText != null)
                Row(
                  children: [
                    node,
                    const SizedBox(width: AppSpace.s3),
                    Expanded(child: timeText),
                  ],
                ),
              body,
            ],
          ),
        ),
      );
    }

    final timeWidth = _timeWidth(context);
    return _button(
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpace.row),
        child: Stack(
          children: [
            Positioned(
              left: timeWidth,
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
                SizedBox(
                  width: timeWidth,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 13),
                    child: timeText,
                  ),
                ),
                SizedBox(
                  width: _railWidth,
                  height: _nodeCenter * 2,
                  child: Center(child: node),
                ),
                const SizedBox(width: AppSpace.s3),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 13, bottom: 13),
                    child: body,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _button(Widget child) => Semantics(
    container: true,
    button: true,
    hint: hint,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.chip),
      child: child,
    ),
  );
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
      double diameter = 24,
      IconData? icon,
    }) {
      final size = scaledIconSize(context, diameter);
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.background,
          border: Border.all(color: color, width: width),
        ),
        child: icon == null
            ? null
            : Icon(icon, size: size * 0.52, color: color),
      );
    }

    return switch (widget.phase) {
      DosePhase.taken => DrawnCheck(
        size: scaledIconSize(context, 26),
        fill: colors.medication,
        mark: colors.textOnPrimary,
        animate: _justTaken,
      ),
      DosePhase.skipped => ring(colors.border, 1.6, icon: AppIcons.remove),
      DosePhase.overdue => ring(colors.primary, 6),
      DosePhase.due => ring(colors.primary, 6),
      DosePhase.anytime => ring(colors.primary, 2.4),
      DosePhase.later => ring(colors.border, 1.8, diameter: 16),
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
    width: scaledIconSize(context, _railWidth),
    height: scaledIconSize(context, _railWidth),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: context.colors.background,
    ),
    child: Icon(icon, size: scaledIconSize(context, 22), color: color),
  );
}

/// Marks the present between what happened and what is still to come.
class _NowMark extends StatelessWidget {
  const _NowMark();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final stacked = usesLargeText(context);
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
          if (!stacked) SizedBox(width: _timeWidth(context), child: label),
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
          if (stacked) ...[const SizedBox(width: AppSpace.s3), label],
          const SizedBox(width: AppSpace.s3),
          Expanded(
            child: ColoredBox(
              color: colors.primary.withValues(alpha: 0.35),
              child: const SizedBox(height: 1.5),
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
        left: usesLargeText(context) ? 0 : _timeWidth(context) + _railWidth,
      ),
      child: TextActionButton(
        text: count == 1
            ? 'View 1 earlier entry'
            : 'View $count earlier entries',
        onPressed: onPressed,
      ),
    ),
  );
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay();

  @override
  Widget build(BuildContext context) => Text(
    'Recorded doses, symptoms, and practice sessions will appear here.',
    style: Theme.of(context).textTheme.bodyMedium,
  );
}
