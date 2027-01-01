import 'dart:async';

import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/canvas_rows.dart' show RowChevron;
import '../widgets/liquid_glass.dart' show raisedDecoration, surfaceDecoration;
import '../widgets/modern_button.dart';
import '../widgets/settle_touches.dart';
import '../widgets/silk.dart';
import '../widgets/smooth_size.dart';
import 'dose_recorder.dart';
import 'dose_to_record.dart';
import 'dose_words.dart';
import 'drawn_check.dart';
import 'home_clock.dart';
import 'keeps_height.dart';

/// The medications at the top of Home. The card is in the same place in every
/// state, for everyone.
///
/// A dose that needs a record is on silk. After the answer, the same card
/// confirms it and offers "Undo". When nothing needs a record, it names the next
/// dose. Its height stays with a `KeepsHeight` around it.
///
/// New content ignores taps for a moment, so the second tap of a tremor cannot
/// record the next dose or undo the last one.
class MedicationCard extends StatefulWidget {
  const MedicationCard({
    super.key,
    required this.slot,
    required this.clock,
    required this.onTake,
    required this.onMore,
    required this.onOpenMedication,
    required this.onUndo,
    required this.onAddMedication,
    required this.onOpen,
    this.receipt,
    this.waiting = const [],
    this.isExpanded = false,
    this.isCompact = false,
    this.isSaving = false,
    this.visit = 0,
    this.roomLimit = double.infinity,
  });

  final MedicationSlot slot;
  final HomeClock clock;

  /// The last answer given on this card, for as long as it can be undone.
  final DoseReceipt? receipt;

  /// All doses that need a record, the ones of [slot] first.
  final List<DoseMoment> waiting;

  /// False for one row while no dose waits.
  final bool isExpanded;

  /// The small form, for a person who put something else first.
  final bool isCompact;
  final bool isSaving;

  /// Counts how often the person came back to Home. A new visit starts at the
  /// height of its content, without an animation.
  final int visit;

  /// The height up to which the card leaves room for the next question. Beyond it
  /// the section below would leave the first view.
  final double roomLimit;

  final ValueChanged<List<PlannedDose>> onTake;

  /// Opens the other answers for a dose, such as skipped.
  final ValueChanged<List<PlannedDose>> onMore;

  /// See [DoseToRecord.onOpenMedication].
  final ValueChanged<PlannedDose> onOpenMedication;
  final VoidCallback onUndo;
  final VoidCallback onAddMedication;

  /// Opens the medications of Health.
  final VoidCallback onOpen;

  /// How long a recorded dose is confirmed before the next one that waits.
  static const Duration hold = Duration(milliseconds: 1700);

  @override
  State<MedicationCard> createState() => _MedicationCardState();
}

enum _Face { waiting, recorded, resting }

class _MedicationCardState extends State<MedicationCard> {
  /// The answer that the silk confirms while another dose waits.
  DoseReceipt? _confirmed;
  Timer? _holdTimer;

  /// True once a save takes long enough that the button should say so.
  bool _slowSave = false;
  Timer? _slowTimer;

  _Face get _face => switch (widget.slot) {
    DosesWaiting() => _Face.waiting,
    _ when widget.receipt != null => _Face.recorded,
    _ => _Face.resting,
  };

  static String _contentOf(MedicationCard card, DoseReceipt? confirmed) =>
      switch (card.slot) {
        DosesWaiting() when confirmed != null => 'confirmed',
        DosesWaiting(:final moment) =>
          moment.doses.map((dose) => dose.key).join('|'),
        _ when card.receipt != null => 'recorded',
        _ => 'resting',
      };

  @override
  void didUpdateWidget(MedicationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSaving != oldWidget.isSaving) _watchSave();

    if (_isNewlyTaken(oldWidget)) {
      _confirmed = widget.receipt;
      _holdTimer?.cancel();
      _holdTimer = Timer(MedicationCard.hold, _showNext);
    } else if (_confirmed != null && widget.receipt == null) {
      _holdTimer?.cancel();
      _confirmed = null;
    }
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _slowTimer?.cancel();
    super.dispose();
  }

  /// Whether all doses that [old] asked about have just been marked as taken,
  /// and another one waits.
  bool _isNewlyTaken(MedicationCard old) {
    final receipt = widget.receipt;
    final asked = old.slot;
    if (receipt == null ||
        identical(receipt, old.receipt) ||
        receipt.mark != DoseMark.taken ||
        asked is! DosesWaiting ||
        widget.slot is! DosesWaiting) {
      return false;
    }
    final answered = {for (final dose in receipt.doses) dose.key};
    return asked.moment.doses.every((dose) => answered.contains(dose.key));
  }

  void _showNext() => setState(() => _confirmed = null);

  void _watchSave() {
    _slowTimer?.cancel();
    if (!widget.isSaving) {
      _slowSave = false;
      return;
    }
    // Most saves finish within a few frames. A spinner for those would only
    // flicker.
    _slowTimer = Timer(
      const Duration(milliseconds: 300),
      () => setState(() => _slowSave = true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final face = _face;
    return SmoothSize(
      key: ValueKey<int>(widget.visit),
      child: SettleTouches(
        trigger: _contentOf(widget, _confirmed),
        // "Undo" stands about where "Mark as taken" was, and no other guard is
        // between it and a second tap.
        duration: face == _Face.recorded
            ? DoseRecorder.defaultSettle
            : kTouchSettle,
        child: AnimatedSwitcher(
          duration: still ? Duration.zero : AppMotion.standard,
          layoutBuilder: _stackOnTop,
          child: SizedBox(
            key: ValueKey<_Face>(face),
            width: double.infinity,
            child: switch (widget.slot) {
              DosesWaiting(:final moment) => _buildSilk(moment, still),
              final slot when widget.receipt != null => _Recorded(
                receipt: widget.receipt!,
                isCompact: widget.isCompact,
                next: _RestingWords.of(context, slot, widget.clock.now()),
                clock: widget.clock,
                onUndo: widget.onUndo,
              ),
              final slot => _Resting(
                words: _RestingWords.of(context, slot, widget.clock.now()),
                clock: widget.clock,
                isExpanded: widget.isExpanded,
                onTap: slot is NoMedications && !slot.hasInactive
                    ? widget.onAddMedication
                    : widget.onOpen,
              ),
            },
          ),
        ),
      ),
    );
  }

  /// Outgoing content does not hold the height. The minimum height of the card
  /// passes through to its surface.
  static Widget _stackOnTop(Widget? current, List<Widget> previous) => Stack(
    alignment: Alignment.topCenter,
    fit: StackFit.passthrough,
    clipBehavior: Clip.none,
    children: [
      for (final child in previous)
        Positioned(left: 0, right: 0, top: 0, child: child),
      ?current,
    ],
  );

  Widget _buildSilk(DoseMoment moment, bool still) {
    final duration = still ? Duration.zero : AppMotion.slow;
    final confirmed = _confirmed;
    final contentKey = ValueKey<String>(_contentOf(widget, confirmed));

    return HeroSurface(
      padding: EdgeInsets.zero,
      seed: 1.3,
      // The boundary keeps the silk out of every frame of the roll.
      child: RepaintBoundary(
        child: SmoothSize(
          duration: duration,
          child: AnimatedSwitcher(
            duration: duration,
            switchInCurve: const Interval(0.25, 1, curve: Curves.easeOutCubic),
            switchOutCurve: const Interval(0.5, 1, curve: Curves.easeInCubic),
            layoutBuilder: _stackOnTop,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: AnimatedBuilder(
                animation: animation,
                child: child,
                // New content rises from below, and old content leaves
                // upwards, as a list that moves on by one.
                builder: (context, inner) => Transform.translate(
                  offset: Offset(
                    0,
                    (child.key == contentKey ? 36 : -28) *
                        (1 - animation.value),
                  ),
                  child: inner,
                ),
              ),
            ),
            child: Container(
              key: contentKey,
              // Short content must not narrow the card.
              width: double.infinity,
              padding: _paddingFor(moment),
              child: confirmed != null
                  ? _Confirmed(receipt: confirmed)
                  : _buildDose(moment),
            ),
          ),
        ),
      ),
    );
  }

  bool _isCompactFor(DoseMoment moment) =>
      widget.isCompact && DoseToRecord.fitsCompact(moment.doses);

  EdgeInsets _paddingFor(DoseMoment moment) =>
      DoseToRecord.paddingOf(context, isCompact: _isCompactFor(moment));

  /// The question about [moment], and below it the number of doses that follow
  /// or the way back from the last answer.
  ///
  /// Before the first answer the card has room for the question that follows, so
  /// the answer moves nothing below it. With larger text that room would be an
  /// empty area in the card, and what stands below is further from the finger.
  Widget _buildDose(DoseMoment moment) {
    final receipt = widget.receipt;
    final others = widget.waiting.skip(1);
    final count = others.fold(0, (sum, other) => sum + other.doses.length);
    final question = _QuestionAndFooter(
      question: _buildQuestion(moment),
      footer: receipt != null
          ? _SilkFooter(text: receipt.message(context), onUndo: widget.onUndo)
          : count > 0
          ? _SilkFooter(
              text: '${counted(count, 'more dose')} to record',
              onOpen: widget.onOpen,
            )
          : null,
    );
    final hasLargerText = MediaQuery.textScalerOf(context).scale(10) > 12;
    if (receipt != null || others.isEmpty || hasLargerText) return question;
    final now = widget.clock.now();
    final answer = DoseReceipt(
      doses: moment.doses,
      mark: DoseMark.taken,
      at: now,
      takenAt: now,
      changes: const [],
    );
    return LeavesRoomFor(
      limit: widget.roomLimit - _paddingFor(moment).vertical,
      next: _QuestionAndFooter(
        question: _buildQuestion(others.first),
        footer: _SilkFooter(
          text: answer.message(context),
          onUndo: widget.onUndo,
        ),
      ),
      child: question,
    );
  }

  Widget _buildQuestion(DoseMoment moment) {
    final now = widget.clock.now();
    final dose = moment.doses.first;
    final isCompact = _isCompactFor(moment);
    return DoseToRecord(
      doses: moment.doses,
      isCompact: isCompact,
      timing: (style) => ClockText(
        clock: widget.clock,
        text: _timing(moment, isShort: isCompact),
        style: style,
      ),
      status: switch (dose.phaseAt(now)) {
        DosePhase.overdue ||
        DosePhase.anytime => doseStatus(context, dose, now),
        _ => null,
      },
      isSaving: _slowSave,
      onTaken: () => widget.onTake(moment.doses),
      onMore: () => widget.onMore(moment.doses),
      onOpenMedication: widget.onOpenMedication,
    );
  }

  /// The countdown runs only until the scheduled time. After it, the time alone
  /// says enough.
  static String Function(BuildContext, DateTime) _timing(
    DoseMoment moment, {
    required bool isShort,
  }) => (context, now) {
    final slot = moment.slot;
    final scheduled = doseTiming(context, slot, now, isShort: isShort);
    return slot == null || !slot.isAfter(now) || usesLargeText(context)
        ? scheduled
        : '$scheduled, ${countdownText(slot, now)}';
  };
}

/// A question at the top of the silk, and a line at its end.
class _QuestionAndFooter extends StatelessWidget {
  const _QuestionAndFooter({required this.question, required this.footer});

  final Widget question;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [question, ?footer],
  );
}

/// The last line of the silk: how many doses follow, or the answer before this
/// one with the way back.
class _SilkFooter extends StatelessWidget {
  const _SilkFooter({required this.text, this.onUndo, this.onOpen});

  final String text;
  final VoidCallback? onUndo;

  /// Opens the doses that [text] counts.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final words = Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.bodyMedium?.copyWith(color: Colors.white),
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.24)),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpace.control),
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.s2),
            child: onUndo == null
                ? MergeSemantics(
                    child: Semantics(
                      button: true,
                      child: InkWell(
                        onTap: onOpen,
                        child: Row(
                          children: [
                            Expanded(child: words),
                            const SizedBox(width: AppSpace.s2),
                            Icon(
                              AppIcons.forward,
                              size: scaledIconSize(context, 18),
                              color: Colors.white,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : AdaptiveRow(
                    trailing: TextActionButton(
                      text: 'Undo',
                      color: Colors.white,
                      onPressed: onUndo,
                    ),
                    child: words,
                  ),
          ),
        ),
      ),
    );
  }
}

/// A dose marked as taken, for a moment before the next one that waits.
class _Confirmed extends StatelessWidget {
  const _Confirmed({required this.receipt});

  final DoseReceipt receipt;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!usesLargeText(context)) ...[
            DrawnCheck(
              size: 56,
              fill: Colors.white,
              mark: SilkPalette.card.deep,
              animate: true,
            ),
            const SizedBox(height: AppSpace.s4),
          ],
          WholeWordText(
            receiptTitle(context, receipt),
            style: textTheme.headlineMedium?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: AppSpace.s1),
          WholeWordText(
            receipt.names,
            style: textTheme.bodyLarge?.copyWith(color: Colors.white),
          ),
        ],
      ),
    );
  }
}

/// The last answer with the way back, and the dose that comes next.
class _Recorded extends StatelessWidget {
  const _Recorded({
    required this.receipt,
    required this.isCompact,
    required this.next,
    required this.clock,
    required this.onUndo,
  });

  final DoseReceipt receipt;

  /// Puts "Undo" beside the answer, so that this is no taller than the small
  /// question that it follows.
  final bool isCompact;
  final _RestingWords next;
  final HomeClock clock;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = context.colors;
    final large = usesLargeText(context);
    final compact = isCompact && !large;
    final title = WholeWordText(
      receiptTitle(context, receipt),
      style: compact ? textTheme.titleMedium : textTheme.titleLarge,
    );
    final names = WholeWordText(receipt.names, style: textTheme.bodyLarge);
    final undo = compact
        ? OutlinedButton(
            onPressed: onUndo,
            child: Text('Undo', textScaler: buttonTextScaler(context)),
          )
        : ModernButton(text: 'Undo', isOutlined: true, onPressed: onUndo);
    final answer = Semantics(
      container: true,
      liveRegion: true,
      child: Row(
        crossAxisAlignment: compact
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          if (!large) ...[
            _RecordMark(mark: receipt.mark, size: compact ? 36 : 44),
            SizedBox(width: compact ? AppSpace.s3 : AppSpace.s4),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, if (!large) names],
            ),
          ),
        ],
      ),
    );
    final following = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1, thickness: 1, color: colors.divider),
        SizedBox(height: compact ? AppSpace.s3 : AppSpace.s4),
        next.build(context, clock, isExpanded: false),
      ],
    );

    return DecoratedBox(
      decoration: surfaceDecoration(
        context,
        // The corners of the silk that was here before.
        borderRadius: BorderRadius.circular(AppRadius.hero),
      ),
      child: Padding(
        padding: EdgeInsets.all(large || compact ? AppSpace.s4 : AppSpace.card),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (compact)
                  AdaptiveRow(trailing: undo, child: answer)
                else ...[
                  answer,
                  SizedBox(height: large ? AppSpace.s2 : AppSpace.s4),
                  undo,
                ],
                // With large text the button comes before the name, which the
                // card showed until now.
                if (large) ...[const SizedBox(height: AppSpace.s3), names],
              ],
            ),
            Padding(
              padding: EdgeInsets.only(
                top: compact ? AppSpace.s3 : AppSpace.s4,
              ),
              child: following,
            ),
          ],
        ),
      ),
    );
  }
}

/// A check for a dose marked as taken, and a minus for one marked as skipped.
class _RecordMark extends StatelessWidget {
  const _RecordMark({required this.mark, required this.size});

  final DoseMark mark;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (mark == DoseMark.taken) {
      return DrawnCheck(
        size: size,
        fill: colors.medication,
        mark: colors.textOnPrimary,
        animate: true,
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: colors.border, width: 2),
      ),
      child: Icon(
        AppIcons.remove,
        size: size * 0.5,
        color: colors.textSecondary,
      ),
    );
  }
}

/// What the card says while no dose needs a record.
class _RestingWords {
  const _RestingWords(
    this.title, {
    this.line,
    this.countdown,
    this.detail,
    this.icon = AppIcons.clock,
    this.isDone = false,
  });

  factory _RestingWords.of(
    BuildContext context,
    MedicationSlot slot,
    DateTime now,
  ) {
    String? later(LaterDose? next) =>
        next == null ? null : laterDoseLabel(context, next, now);
    return switch (slot) {
      NextDoseToday(
        :final next,
        :final recorded,
        :final total,
        :final isPartial,
      ) =>
        _RestingWords(
          'Next dose at ${clockTime(context, next.slot!)}',
          line: doseNames(next.doses),
          countdown: (_, now) => sentence(countdownText(next.slot!, now)),
          detail: switch (recordedOfDay(
            recorded,
            total,
            isPartial: isPartial,
          )) {
            null => null,
            final count => '$count today',
          },
        ),
      DosesComplete(
        :final taken,
        :final skipped,
        :final next,
        :final isPartial,
      ) =>
        _RestingWords(
          completeDayLabel(isPartial: isPartial),
          line: later(next),
          detail: taken + skipped == 0
              ? null
              : doseCounts(taken: taken, skipped: skipped),
          isDone: true,
        ),
      NoDosesToday(:final next, :final isPartial) => _RestingWords(
        isPartial
            ? completeDayLabel(isPartial: true)
            : 'No doses scheduled today',
        line: later(next),
      ),
      NoMedications(:final hasInactive) => _RestingWords(
        hasInactive ? 'No active medications' : 'No medications yet',
        line: hasInactive
            ? "Add a medication, or resume tracking one you've used before."
            : 'Add your medications to start tracking your daily doses.',
        icon: AppIcons.medication,
      ),
      // The silk shows these.
      DosesWaiting() => const _RestingWords(''),
    };
  }

  final String title;

  final String? line;

  /// Follows the clock. This and [detail] are only for the larger card.
  final String Function(BuildContext context, DateTime now)? countdown;
  final String? detail;
  final IconData icon;
  final bool isDone;

  Widget build(
    BuildContext context,
    HomeClock clock, {
    required bool isExpanded,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final colors = context.colors;
    final size = scaledIconSize(context, 26);
    return Row(
      crossAxisAlignment: isExpanded
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        if (!usesLargeText(context)) ...[
          isDone
              ? DrawnCheck(
                  size: size,
                  fill: colors.medication,
                  mark: colors.textOnPrimary,
                )
              : Icon(icon, size: size, color: colors.medication),
          const SizedBox(width: AppSpace.s3),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              WholeWordText(
                title,
                style: isExpanded ? textTheme.titleLarge : textTheme.titleSmall,
              ),
              if (line case final line?)
                WholeWordText(line, style: textTheme.bodyMedium),
              if (isExpanded) ...[
                if (countdown case final countdown?)
                  ClockText(
                    clock: clock,
                    text: countdown,
                    style: textTheme.bodyMedium,
                  ),
                if (detail case final detail?)
                  Text(detail, style: textTheme.bodyMedium),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The card while no dose needs a record: one row, or a larger card for a person
/// who chose the medications. The whole surface is the button.
class _Resting extends StatelessWidget {
  const _Resting({
    required this.words,
    required this.clock,
    required this.isExpanded,
    required this.onTap,
  });

  final _RestingWords words;
  final HomeClock clock;
  final bool isExpanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.card);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: DecoratedBox(
          decoration: raisedDecoration(context, borderRadius: radius),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppSpace.row),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppSpace.s4,
                    vertical: isExpanded ? AppSpace.card : AppSpace.s2,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: words.build(
                          context,
                          clock,
                          isExpanded: isExpanded,
                        ),
                      ),
                      const SizedBox(width: AppSpace.s2),
                      const RowChevron(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
