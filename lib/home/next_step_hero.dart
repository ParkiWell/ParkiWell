import 'dart:async';

import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../widgets/modern_button.dart';
import '../widgets/silk.dart';
import '../widgets/smooth_size.dart';
import '../widgets/status_card.dart';
import 'dose_recorder.dart';
import 'dose_to_record.dart';
import 'dose_words.dart';
import 'drawn_check.dart';
import 'home_clock.dart';

/// What Home leads with. A dose that needs a record is on silk, the state of
/// the day is on a neutral card, and a suggestion is plain text above the quick
/// action it refers to.
///
/// A dose marked as taken shows a drawn check for a moment, and then the
/// next step rolls in. The button that rolls in ignores taps until it has
/// settled, so a second tap of a tremor cannot record the next dose.
class NextStepHero extends StatefulWidget {
  final NextStep step;
  final HomeClock clock;
  final DoseRecorder recorder;
  final VoidCallback onAddMedication;
  final void Function(List<PlannedDose> doses) onTake;

  /// Opens the other answers for a dose, such as skipped.
  final void Function(List<PlannedDose> doses) onMore;

  const NextStepHero({
    super.key,
    required this.step,
    required this.clock,
    required this.recorder,
    required this.onAddMedication,
    required this.onTake,
    required this.onMore,
  });

  /// How long the finished dose stays before the next step.
  static const Duration hold = Duration(milliseconds: 1700);

  /// How long a new step ignores taps.
  static const Duration settle = Duration(milliseconds: 600);

  @override
  State<NextStepHero> createState() => _NextStepHeroState();
}

class _NextStepHeroState extends State<NextStepHero> {
  late NextStep _shown = widget.step;
  DoseReceipt? _seen;

  /// The answer on display while the hero confirms it.
  DoseReceipt? _finished;
  bool _settling = false;

  /// True once a save takes long enough that the button should say so.
  bool _slowSave = false;
  Timer? _slowTimer;
  Timer? _holdTimer;
  Timer? _settleTimer;

  @override
  void initState() {
    super.initState();
    _seen = widget.recorder.receipt;
    widget.recorder.addListener(_onAnswer);
  }

  @override
  void didUpdateWidget(NextStepHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_finished == null) _show(widget.step);
  }

  @override
  void dispose() {
    widget.recorder.removeListener(_onAnswer);
    _slowTimer?.cancel();
    _holdTimer?.cancel();
    _settleTimer?.cancel();
    super.dispose();
  }

  void _onAnswer() {
    _slowTimer?.cancel();
    if (widget.recorder.isSaving) {
      // Most saves finish within a few frames. A spinner for those would
      // only flicker.
      _slowTimer = Timer(const Duration(milliseconds: 300), () {
        if (mounted) setState(() => _slowSave = true);
      });
      return;
    }
    if (_slowSave) setState(() => _slowSave = false);

    final receipt = widget.recorder.receipt;
    if (receipt == null) {
      // The answer was undone, so there is nothing to confirm.
      _seen = null;
      if (_finished != null) _moveOn();
      return;
    }
    if (identical(receipt, _seen)) return;
    _seen = receipt;
    if (receipt.mark != DoseMark.taken || !_answersShownStep(receipt)) return;
    _holdTimer?.cancel();
    setState(() => _finished = receipt);
    _holdTimer = Timer(NextStepHero.hold, _moveOn);
  }

  bool _answersShownStep(DoseReceipt receipt) {
    final step = _shown;
    return step is TakeDoseStep &&
        step.doses.every(
          (dose) => receipt.doses.any(
            (answered) =>
                answered.scheduleId == dose.scheduleId &&
                answered.slot == dose.slot,
          ),
        );
  }

  void _moveOn() {
    _holdTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _finished = null;
      _show(widget.step, force: true);
    });
  }

  void _show(NextStep step, {bool force = false}) {
    if (step.key != _shown.key || force) {
      _settling = true;
      _settleTimer?.cancel();
      _settleTimer = Timer(NextStepHero.settle, () {
        if (mounted) setState(() => _settling = false);
      });
    }
    _shown = step;
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final onSilk = _finished != null || _shown is TakeDoseStep;
    return SmoothSize(
      child: AnimatedSwitcher(
        duration: still ? Duration.zero : const Duration(milliseconds: 260),
        layoutBuilder: _stackOnTop,
        child: SizedBox(
          key: ValueKey<String>(onSilk ? 'silk' : _shown.key),
          width: double.infinity,
          child: IgnorePointer(
            ignoring: _settling,
            child: onSilk ? _buildSilk(still) : _buildState(),
          ),
        ),
      ),
    );
  }

  /// Outgoing content does not hold the height.
  static Widget _stackOnTop(Widget? current, List<Widget> previous) => Stack(
    alignment: Alignment.topCenter,
    clipBehavior: Clip.none,
    children: [
      for (final child in previous)
        Positioned(left: 0, right: 0, top: 0, child: child),
      ?current,
    ],
  );

  Widget _buildState() => switch (_shown) {
    AddMedicationStep() => StatusCard(
      title: 'Add your medications',
      lines: const [
        'Add your medications and their schedules to keep track of your doses.',
      ],
      icon: AppIcons.medication,
      actions: [
        ModernButton(
          text: 'Add a medication',
          icon: AppIcons.add,
          onPressed: widget.onAddMedication,
        ),
      ],
    ),
    PracticeStep(:final isSpeech) => _Suggestion(
      title: isSpeech ? 'Speech practice' : 'Movement practice',
      line: 'No ${isSpeech ? 'speech' : 'movement'} session recorded today.',
    ),
    WaitStep(:final next) => ValueListenableBuilder<DateTime>(
      valueListenable: widget.clock,
      builder: (context, now, _) {
        final slot = next.first.slot!;
        return StatusCard(
          title: 'No doses to record right now',
          lines: [
            'Next dose at ${clockTime(context, slot)}, '
                '${countdownText(slot, now)}',
          ],
          icon: AppIcons.clock,
        );
      },
    ),
    AllDoneStep(:final dosesTaken, :final dosesSkipped, :final next) =>
      StatusCard(
        title: dosesTaken + dosesSkipped == 0
            ? 'Nothing else scheduled for today'
            : "Today's medications are recorded",
        lines: [
          if (dosesTaken + dosesSkipped > 0)
            doseCounts(taken: dosesTaken, skipped: dosesSkipped),
          if (next != null) laterDoseLabel(context, next, widget.clock.now()),
        ],
        // A check confirms records, so a day without any has none.
        tone: dosesTaken + dosesSkipped > 0
            ? StatusTone.done
            : StatusTone.neutral,
        icon: dosesTaken + dosesSkipped > 0 ? null : AppIcons.clock,
      ),
    TakeDoseStep() => const SizedBox.shrink(),
  };

  Widget _buildSilk(bool still) {
    final duration = still ? Duration.zero : const Duration(milliseconds: 420);
    final finished = _finished;
    final step = _shown;
    final contentKey = ValueKey<String>(
      finished == null ? _shown.key : 'finished',
    );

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
              padding: const EdgeInsets.fromLTRB(
                AppSpace.card,
                AppSpace.s6,
                AppSpace.card,
                AppSpace.s4,
              ),
              child: finished != null
                  ? _FinishedContent(receipt: finished)
                  : step is TakeDoseStep
                  ? _buildDose(step)
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDose(TakeDoseStep step) => DoseToRecord(
    doses: step.doses,
    timing: (style) =>
        ClockText(clock: widget.clock, text: _timing(step), style: style),
    isNotRecorded: switch (step.doses.first.phaseAt(widget.clock.now())) {
      DosePhase.overdue || DosePhase.anytime => true,
      _ => false,
    },
    isSaving: _slowSave,
    onTaken: () => widget.onTake(step.doses),
    onMore: () => widget.onMore(step.doses),
  );

  /// The countdown runs only until the scheduled time. After it, the time alone
  /// says enough.
  static String Function(BuildContext, DateTime) _timing(TakeDoseStep step) =>
      (context, now) {
        final slot = step.slot;
        final scheduled = scheduledLabel(context, slot, now);
        return slot == null || !slot.isAfter(now)
            ? scheduled
            : '$scheduled, ${countdownText(slot, now)}';
      };
}

/// A suggestion for the day. The quick action below it does the work.
class _Suggestion extends StatelessWidget {
  final String title;
  final String line;

  const _Suggestion({required this.title, required this.line});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: textTheme.headlineSmall),
        ),
        const SizedBox(height: AppSpace.s1),
        Text(line, style: textTheme.bodyMedium),
      ],
    );
  }
}

class _FinishedContent extends StatelessWidget {
  final DoseReceipt receipt;

  const _FinishedContent({required this.receipt});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final count = receipt.doses.length;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DrawnCheck(
            size: 56,
            fill: Colors.white,
            mark: SilkPalette.card.deep,
            animate: true,
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            count == 1 ? 'Dose recorded' : '$count doses recorded',
            style: textTheme.headlineMedium?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: AppSpace.s2),
          Text(
            '${receipt.names}, taken at '
            '${clockTime(context, receipt.takenAt!)}',
            style: textTheme.bodyLarge?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: AppSpace.s2),
        ],
      ),
    );
  }
}
