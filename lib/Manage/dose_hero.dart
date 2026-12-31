import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseMark;
import '../home/dose_to_record.dart';
import '../home/dose_words.dart';
import '../home/drawn_check.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/silk.dart';
import '../widgets/smooth_size.dart';
import '../widgets/status_card.dart';
import 'medication_day.dart';

/// The state of today's doses: a prominent card for a dose that needs a record
/// now, and a neutral one otherwise.
class DoseHero extends StatelessWidget {
  final DoseMoment? moment;
  final MedicationDay day;

  /// The next planned dose on a later day.
  final LaterDose? upNext;

  /// Set for a short time after the doses in [moment] were recorded. The
  /// card confirms this answer before it moves on.
  final DoseMark? settled;
  final bool showName;

  /// See [DoseToRecord.isCompact].
  final bool isCompact;

  /// True when the doses of today belong to records of another medication or
  /// another time, so that [day] is empty although they are recorded.
  final bool isRecordedElsewhere;

  /// True when a dose of today can be missing in [day], see `TodayPlan.unlisted`.
  final bool isPartial;
  final ValueChanged<List<PlannedDose>> onTaken;
  final ValueChanged<List<PlannedDose>> onMore;

  /// See [DoseToRecord.onOpenMedication].
  final ValueChanged<PlannedDose>? onOpenMedication;

  const DoseHero({
    super.key,
    required this.moment,
    required this.day,
    required this.onTaken,
    required this.onMore,
    this.onOpenMedication,
    this.upNext,
    this.settled,
    this.showName = true,
    this.isCompact = false,
    this.isRecordedElsewhere = false,
    this.isPartial = false,
  });

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final current = moment;
    final needsRecord = current != null && current.phase != DosePhase.later;
    return SmoothSize(
      duration: const Duration(milliseconds: 320),
      child: AnimatedSwitcher(
        duration: still ? Duration.zero : const Duration(milliseconds: 320),
        // The outgoing text leaves at once, so two times never overlap.
        reverseDuration: Duration.zero,
        layoutBuilder: (child, _) => child ?? const SizedBox.shrink(),
        child: SizedBox(
          key: ValueKey(
            needsRecord
                ? '${current.slot}-${current.doses.map((d) => d.scheduleId)}'
                : 'resting',
          ),
          width: double.infinity,
          child: needsRecord
              ? _buildMoment(context, current)
              : _buildResting(context, current),
        ),
      ),
    );
  }

  Widget _buildMoment(BuildContext context, DoseMoment moment) {
    final now = DateTime.now();
    final compact = isCompact && DoseToRecord.fitsCompact(moment.doses);
    final body = DoseToRecord(
      doses: moment.doses,
      isCompact: compact,
      timing: (style) => WholeWordText(
        doseTiming(context, moment.slot, now, isShort: compact),
        // One line of large text needs no room between lines.
        style: usesLargeText(context) ? style?.copyWith(height: 1.2) : style,
      ),
      status: moment.phase == DosePhase.due
          ? null
          : doseStatus(context, moment.doses.first, now),
      showName: showName,
      onTaken: () => onTaken(moment.doses),
      onMore: () => onMore(moment.doses),
      onOpenMedication: onOpenMedication,
    );
    final mark = settled;
    return HeroSurface(
      seed: 1.3,
      padding: DoseToRecord.paddingOf(context, isCompact: compact),
      child: mark == null
          ? body
          // The confirmation takes the exact place of the content it confirms,
          // so nothing below the card moves while the finger is still near it.
          : Stack(
              children: [
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainState: true,
                  maintainAnimation: true,
                  child: body,
                ),
                Positioned.fill(
                  child: _Settled(mark: mark, doses: moment.doses),
                ),
              ],
            ),
    );
  }

  Widget _buildResting(BuildContext context, DoseMoment? later) {
    final following = upNext;
    final isComplete = later == null && (day.isComplete || isRecordedElsewhere);
    // The schedule shows a dose for today, so the card must not deny it.
    final isFirst =
        later == null && !isComplete && (following?.isFirst ?? false);
    return StatusCard(
      title: later != null
          ? 'Next dose today at ${clockTime(context, later.slot!)}'
          : isComplete
          ? completeDayLabel(isPartial: isPartial)
          : isFirst
          ? firstDoseLabel(context, following!, DateTime.now())
          : isPartial
          ? completeDayLabel(isPartial: true)
          : 'No doses scheduled today',
      lines: [
        if (later != null && showName) doseNames(later.doses),
        if (isComplete && day.doses.isNotEmpty)
          doseCounts(taken: day.takenCount, skipped: day.skippedCount),
        if (later == null && following != null && !isFirst)
          laterDoseLabel(context, following, DateTime.now()),
      ],
      tone: isComplete ? StatusTone.done : StatusTone.neutral,
      icon: isComplete ? null : AppIcons.clock,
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
    final title = taken ? 'Marked as taken' : 'Marked as skipped';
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
                DrawnCheck(
                  size: 72,
                  fill: Colors.white,
                  mark: SilkPalette.card.deep,
                  animate: true,
                )
              else
                Container(
                  width: 72,
                  height: 72,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    AppIcons.remove,
                    size: 34,
                    color: SilkPalette.card.deep,
                  ),
                ),
              const SizedBox(height: AppSpace.s3),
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
