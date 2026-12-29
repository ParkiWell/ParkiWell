import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark;
import '../home/drawn_check.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/modern_button.dart';
import '../widgets/silk.dart';
import 'day_words.dart';
import 'medication_day.dart';

/// Navy label on a white capsule: 10:1 on white in both themes.
const Color _capsuleInk = Color(0xFF12388F);

/// The next dose, large, with the buttons that record it.
class DoseHero extends StatelessWidget {
  final DoseMoment? moment;

  /// Shown when [moment] is null, such as "Next dose tomorrow at 8:00 AM".
  final String? upNext;

  /// True when every dose of the day is recorded. Otherwise a null [moment]
  /// means that nothing is planned.
  final bool isComplete;

  /// Set for a short time after the doses in [moment] were recorded. The
  /// card confirms this answer before it moves on.
  final DoseMark? settled;
  final bool showName;
  final ValueChanged<List<PlannedDose>> onTaken;
  final ValueChanged<List<PlannedDose>> onSkipped;

  const DoseHero({
    super.key,
    required this.moment,
    required this.isComplete,
    required this.onTaken,
    required this.onSkipped,
    this.upNext,
    this.settled,
    this.showName = true,
  });

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final duration = still ? Duration.zero : const Duration(milliseconds: 320);
    final current = moment;
    final content = current == null
        ? _RestingContent(
            key: const ValueKey('resting'),
            isComplete: isComplete,
            upNext: upNext,
          )
        : _MomentContent(
            key: ValueKey(
              '${current.slot}-${current.doses.map((d) => d.scheduleId)}',
            ),
            moment: current,
            settled: settled,
            showName: showName,
            onTaken: onTaken,
            onSkipped: onSkipped,
          );

    return HeroSurface(
      seed: 1.3,
      child: AnimatedSize(
        duration: duration,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: duration,
          // The outgoing text leaves at once, so two times never overlap.
          reverseDuration: Duration.zero,
          layoutBuilder: (child, _) => child ?? const SizedBox.shrink(),
          child: SizedBox(
            key: content.key,
            width: double.infinity,
            child: content,
          ),
        ),
      ),
    );
  }
}

class _MomentContent extends StatelessWidget {
  final DoseMoment moment;
  final DoseMark? settled;
  final bool showName;
  final ValueChanged<List<PlannedDose>> onTaken;
  final ValueChanged<List<PlannedDose>> onSkipped;

  const _MomentContent({
    super.key,
    required this.moment,
    required this.settled,
    required this.showName,
    required this.onTaken,
    required this.onSkipped,
  });

  static const int _namesShown = 4;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final doses = moment.doses;
    final slot = moment.slot;
    final now = DateTime.now();
    final day = slot == null ? 'Today' : dayLabel(slot, now);
    final hidden = doses.length - _namesShown;
    final names = [
      for (final dose in doses.take(hidden > 0 ? _namesShown : doses.length))
        dose.name,
      if (hidden > 0) 'and $hidden more',
    ];
    final note = switch (moment.phase) {
      DosePhase.later => 'Your next dose.',
      _ when day == 'Yesterday' => 'From yesterday. Not recorded yet.',
      DosePhase.overdue => 'Not recorded yet.',
      _ => null,
    };
    final single = doses.length == 1 ? doses.single : null;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                slot == null ? 'Any time' : clockTime(context, slot),
                // A clock time breaks badly across lines, and it is already
                // the largest text in the app.
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.3),
                style: textTheme.displayMedium?.copyWith(color: Colors.white),
              ),
              if (showName) ...[
                const SizedBox(height: 10),
                for (final name in names)
                  Text(
                    name,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleLarge?.copyWith(color: Colors.white),
                  ),
              ],
              if (showName && single != null && single.details.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  single.details,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyLarge?.copyWith(color: Colors.white),
                ),
              ],
              if (note != null) ...[
                const SizedBox(height: 10),
                Text(
                  note,
                  style: textTheme.bodyLarge?.copyWith(color: Colors.white),
                ),
              ],
            ],
          ),
        ),
        if (moment.phase != DosePhase.later) ...[
          const SizedBox(height: 24),
          _DoseButtons(
            doses: doses,
            onTaken: () => onTaken(doses),
            onSkipped: single == null ? null : () => onSkipped(doses),
          ),
        ],
      ],
    );

    final mark = settled;
    if (mark == null) return body;
    // The confirmation takes the exact place of the content it confirms, so
    // nothing below the card moves while the finger is still near it.
    return Stack(
      children: [
        Visibility(
          visible: false,
          maintainSize: true,
          maintainState: true,
          maintainAnimation: true,
          child: body,
        ),
        Positioned.fill(
          child: _Settled(mark: mark, doses: doses),
        ),
      ],
    );
  }
}

class _DoseButtons extends StatelessWidget {
  final List<PlannedDose> doses;
  final VoidCallback onTaken;
  final VoidCallback? onSkipped;

  const _DoseButtons({
    required this.doses,
    required this.onTaken,
    required this.onSkipped,
  });

  @override
  Widget build(BuildContext context) {
    final taken = ModernButton(
      text: switch (doses.length) {
        1 => 'Taken',
        2 => 'Both taken',
        final count => 'All $count taken',
      },
      icon: AppIcons.check,
      backgroundColor: Colors.white,
      textColor: _capsuleInk,
      onPressed: onTaken,
    );
    if (onSkipped == null) {
      return SizedBox(width: double.infinity, child: taken);
    }
    final skip = OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: Colors.white.withValues(alpha: 0.10),
        minimumSize: const Size(96, AppSpace.control),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.7)),
      ),
      onPressed: onSkipped,
      child: Text(
        'Skip',
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2),
      ),
    );
    // At large text sizes the two labels no longer fit side by side.
    if (MediaQuery.textScalerOf(context).scale(10) > 15) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [taken, const SizedBox(height: 12), skip],
      );
    }
    return Row(
      children: [
        Expanded(child: taken),
        const SizedBox(width: 14),
        skip,
      ],
    );
  }
}

class _Settled extends StatelessWidget {
  final DoseMark mark;
  final List<PlannedDose> doses;

  const _Settled({required this.mark, required this.doses});

  @override
  Widget build(BuildContext context) {
    final taken = mark == DoseMark.taken;
    final title = taken ? 'Taken' : 'Skipped';
    return Semantics(
      liveRegion: true,
      label: '$title. ${joinWords([for (final dose in doses) dose.name])}.',
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (taken)
                const DrawnCheck(
                  size: 76,
                  fill: Colors.white,
                  mark: _capsuleInk,
                  animate: true,
                )
              else
                Container(
                  width: 76,
                  height: 76,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    AppIcons.remove,
                    size: 34,
                    color: _capsuleInk,
                  ),
                ),
              const SizedBox(height: 14),
              Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.headlineSmall?.copyWith(color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RestingContent extends StatelessWidget {
  final bool isComplete;
  final String? upNext;

  const _RestingContent({super.key, required this.isComplete, this.upNext});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isComplete) ...[
            const DrawnCheck(size: 52, fill: Colors.white, mark: _capsuleInk),
            const SizedBox(height: 18),
          ],
          Text(
            isComplete ? 'All done for today' : 'No doses today',
            style: textTheme.headlineMedium?.copyWith(color: Colors.white),
          ),
          if (upNext != null) ...[
            const SizedBox(height: 8),
            Text(
              upNext!,
              style: textTheme.bodyLarge?.copyWith(color: Colors.white),
            ),
          ],
        ],
      ),
    );
  }
}

/// Invites the first medication. It takes the place of [DoseHero] while
/// there is nothing to take.
class FirstMedicationHero extends StatelessWidget {
  final Key? buttonKey;
  final VoidCallback onAdd;

  const FirstMedicationHero({super.key, required this.onAdd, this.buttonKey});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return HeroSurface(
      seed: 1.3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 28),
          Semantics(
            header: true,
            child: Text(
              'Know what you took, and when',
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.6),
              style: textTheme.headlineLarge?.copyWith(color: Colors.white),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Add a medication once. After that, each dose is one tap.',
            style: textTheme.bodyLarge?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 26),
          KeyedSubtree(
            key: buttonKey,
            child: ModernButton(
              text: 'Add a medication',
              icon: AppIcons.add,
              backgroundColor: Colors.white,
              textColor: _capsuleInk,
              onPressed: onAdd,
            ),
          ),
        ],
      ),
    );
  }
}
