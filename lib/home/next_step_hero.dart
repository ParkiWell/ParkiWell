import 'dart:async';

import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../widgets/modern_button.dart';
import '../widgets/silk.dart';
import 'dose_recorder.dart';
import 'drawn_check.dart';
import 'home_clock.dart';

/// What the hero can start besides recording a dose.
class HomeActions {
  final VoidCallback addMedication;
  final VoidCallback logSymptom;
  final VoidCallback openMovement;
  final VoidCallback openSpeech;

  const HomeActions({
    required this.addMedication,
    required this.logSymptom,
    required this.openMovement,
    required this.openSpeech,
  });
}

/// The one thing to do now, on silk.
///
/// A dose marked as taken shows a drawn check for a moment, and then the
/// next step rolls in. The button that rolls in ignores taps until it has
/// settled, so a second tap of a tremor cannot record the next dose.
class NextStepHero extends StatefulWidget {
  final NextStep step;
  final HomeClock clock;
  final DoseRecorder recorder;
  final HomeActions actions;
  final void Function(List<PlannedDose> doses) onTake;

  /// Opens the other answers for a dose: skipped, or taken earlier.
  final void Function(List<PlannedDose> doses) onMore;

  const NextStepHero({
    super.key,
    required this.step,
    required this.clock,
    required this.recorder,
    required this.actions,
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

  /// The answer on display while the hero celebrates it.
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
      // The answer was undone, so there is nothing to celebrate.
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
    final duration = still ? Duration.zero : const Duration(milliseconds: 420);
    final finished = _finished;
    final contentKey = ValueKey<String>(
      finished == null ? _shown.key : 'finished',
    );

    return HeroSurface(
      padding: EdgeInsets.zero,
      seed: 1.3,
      // The boundary keeps the silk out of every frame of the roll.
      child: RepaintBoundary(
        child: AnimatedSize(
          duration: duration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: duration,
            switchInCurve: const Interval(0.25, 1, curve: Curves.easeOutCubic),
            switchOutCurve: const Interval(0.5, 1, curve: Curves.easeInCubic),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [
                // Outgoing content does not hold the height.
                for (final child in previous)
                  Positioned(left: 0, right: 0, top: 0, child: child),
                ?current,
              ],
            ),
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
              padding: const EdgeInsets.fromLTRB(26, 28, 26, 24),
              child: IgnorePointer(
                ignoring: _settling,
                child: finished == null
                    ? _StepContent(
                        hero: widget,
                        step: _shown,
                        isSaving: _slowSave,
                      )
                    : _FinishedContent(receipt: finished),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The large line of the hero. It stops growing at 1.5 times, where a long
/// medication name still fits.
class _HeroTitle extends StatelessWidget {
  final String text;

  const _HeroTitle(this.text);

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      maxLines: 4,
      overflow: TextOverflow.ellipsis,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
        color: Colors.white,
        fontSize: 30,
        letterSpacing: -0.7,
        height: 1.14,
      ),
    ),
  );
}

TextStyle? _lineStyle(BuildContext context, {bool strong = false}) =>
    Theme.of(context).textTheme.bodyLarge?.copyWith(
      color: Colors.white,
      fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
    );

class _StepContent extends StatelessWidget {
  final NextStepHero hero;
  final NextStep step;
  final bool isSaving;

  const _StepContent({
    required this.hero,
    required this.step,
    required this.isSaving,
  });

  @override
  Widget build(BuildContext context) => switch (step) {
    final TakeDoseStep step => _DoseContent(
      hero: hero,
      step: step,
      isSaving: isSaving,
    ),
    AddMedicationStep() => _ActionContent(
      title: 'Add your first medication',
      line: 'Home will show each dose when it is due.',
      action: 'Add a medication',
      onPressed: hero.actions.addMedication,
    ),
    LogSymptomStep() => _ActionContent(
      title: 'How are you feeling today?',
      line: 'A short note helps you see changes over time.',
      action: 'Log how you feel',
      onPressed: hero.actions.logSymptom,
    ),
    PracticeStep(isSpeech: true, :final week) => _ActionContent(
      title: 'Time for speech practice',
      line: _weekLine(week),
      action: 'Choose a speech session',
      onPressed: hero.actions.openSpeech,
    ),
    PracticeStep(:final week) => _ActionContent(
      title: 'Time to move',
      line: _weekLine(week),
      action: 'Start a movement session',
      onPressed: hero.actions.openMovement,
    ),
    WaitStep(:final next) => _WaitContent(clock: hero.clock, next: next),
    final AllDoneStep step => _DoneContent(step: step),
  };

  static String _weekLine(WeekPractice week) => week.done == 0
      ? 'Your goal is ${week.goal} ${week.goal == 1 ? 'session' : 'sessions'} '
            'this week.'
      : '${week.done} of ${week.goal} sessions done this week.';
}

/// White capsule on silk. Its label is the deep blue of the cloth in both
/// themes.
class _HeroButton extends StatelessWidget {
  final String text;
  final VoidCallback onPressed;
  final bool isLoading;

  const _HeroButton({
    required this.text,
    required this.onPressed,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) => ModernButton(
    text: text,
    isLoading: isLoading,
    width: double.infinity,
    backgroundColor: Colors.white,
    textColor: SilkPalette.card.deep,
    onPressed: onPressed,
  );
}

class _DoseContent extends StatelessWidget {
  final NextStepHero hero;
  final TakeDoseStep step;
  final bool isSaving;

  const _DoseContent({
    required this.hero,
    required this.step,
    required this.isSaving,
  });

  /// More names than this are summed up, so the button stays in view.
  static const int _maxNames = 3;

  String _timing(BuildContext context, DateTime now) {
    final slot = step.slot;
    if (slot == null) return 'For today, at any time';
    final time = clockTime(context, slot);
    if (step.doses.first.phaseAt(now) == DosePhase.overdue) {
      final yesterday = slot.day != now.day ? ' yesterday' : '';
      return 'Was due at $time$yesterday';
    }
    final countdown = countdownText(slot, now);
    return countdown == 'now'
        ? 'Due now, at $time'
        : 'Due at $time, $countdown';
  }

  @override
  Widget build(BuildContext context) {
    final doses = step.doses;
    final slot = step.slot;
    final names = doses.map((dose) => dose.name).toList();
    final summed = names.length > _maxNames;
    // The second answer appears once "taken now" may no longer be true.
    final offersMore =
        slot == null ||
        doses.first.phaseAt(hero.clock.now()) == DosePhase.overdue;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (summed)
          _HeroTitle('${names.length} medications')
        else
          for (final name in names) _HeroTitle(name),
        const SizedBox(height: 10),
        ClockText(
          clock: hero.clock,
          text: _timing,
          style: _lineStyle(context, strong: true),
        ),
        if (summed) ...[
          const SizedBox(height: 4),
          Text(names.join(', '), style: _lineStyle(context)),
        ] else if (doses.length == 1 && doses.single.details.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            doses.single.details,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: _lineStyle(context),
          ),
        ],
        const SizedBox(height: 26),
        _HeroButton(
          text: switch (doses.length) {
            1 => 'Mark as taken',
            2 => 'Mark both as taken',
            final count => 'Mark all $count as taken',
          },
          isLoading: isSaving,
          onPressed: () => hero.onTake(doses),
        ),
        if (offersMore) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                minimumSize: const Size(64, 52),
              ),
              onPressed: () => hero.onMore(doses),
              child: Text(
                slot == null
                    ? 'Skipped it today'
                    : 'Took it earlier or skipped it',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ActionContent extends StatelessWidget {
  final String title;
  final String line;
  final String action;
  final VoidCallback onPressed;

  const _ActionContent({
    required this.title,
    required this.line,
    required this.action,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _HeroTitle(title),
      const SizedBox(height: 10),
      Text(line, style: _lineStyle(context)),
      const SizedBox(height: 26),
      _HeroButton(text: action, onPressed: onPressed),
    ],
  );
}

class _WaitContent extends StatelessWidget {
  final HomeClock clock;
  final List<PlannedDose> next;

  const _WaitContent({required this.clock, required this.next});

  @override
  Widget build(BuildContext context) {
    final slot = next.first.slot!;
    final names = next.length == 1
        ? next.single.name
        : '${next.length} medications';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _HeroTitle('Nothing due right now'),
        const SizedBox(height: 10),
        Text('Next is $names', style: _lineStyle(context)),
        const SizedBox(height: 4),
        ClockText(
          clock: clock,
          text: (context, now) =>
              'At ${clockTime(context, slot)}, ${countdownText(slot, now)}',
          style: _lineStyle(context, strong: true),
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

class _DoneContent extends StatelessWidget {
  final AllDoneStep step;

  const _DoneContent({required this.step});

  String get _doses {
    final taken = step.dosesTaken;
    final skipped = step.dosesSkipped;
    if (taken == 0 && skipped == 0) return '';
    final takenText = '$taken ${taken == 1 ? 'dose' : 'doses'} taken';
    return skipped == 0 ? '$takenText.' : '$takenText, $skipped skipped.';
  }

  @override
  Widget build(BuildContext context) {
    final tomorrow = step.firstTomorrow;
    final lines = [
      if (_doses.isNotEmpty) _doses,
      if (tomorrow != null)
        'Your first dose tomorrow is at ${clockTime(context, tomorrow)}.',
      if (_doses.isEmpty && tomorrow == null)
        'Rest well, and see you tomorrow.',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DrawnCheck(
          size: 52,
          fill: Colors.white,
          mark: SilkPalette.card.deep,
          animate: true,
        ),
        const SizedBox(height: 22),
        const _HeroTitle('All done for today'),
        for (final line in lines) ...[
          const SizedBox(height: 6),
          Text(line, style: _lineStyle(context)),
        ],
        const SizedBox(height: 6),
      ],
    );
  }
}

class _FinishedContent extends StatelessWidget {
  final DoseReceipt receipt;

  const _FinishedContent({required this.receipt});

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DrawnCheck(
          size: 64,
          fill: Colors.white,
          mark: SilkPalette.card.deep,
          animate: true,
        ),
        const SizedBox(height: 24),
        _HeroTitle('Taken at ${clockTime(context, receipt.takenAt!)}'),
        const SizedBox(height: 10),
        Text(receipt.names, style: _lineStyle(context)),
        const SizedBox(height: 26),
      ],
    ),
  );
}
