import 'dart:async';

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/silk.dart';
import 'motion_reference_library.dart';
import 'motion_pose_compare.dart';
import 'motion_exercise_catalog.dart';
import 'motion_coach_layout.dart';
import 'motion_feedback_copy.dart';
import 'motion_report_compare.dart';
import 'motion_report_evidence.dart';
import 'motion_report_playback.dart';
import 'motion_report_repetitions.dart';

/// The written report on one exercise, from the verdict to the evidence.
///
/// It serves a video that was just checked, where [playback] is set, and an
/// earlier result from the history, where the video no longer exists.
class MotionReportPage extends StatefulWidget {
  const MotionReportPage({
    super.key,
    required this.title,
    required this.report,
    required this.actions,
    this.comparison,
    this.playback,
    this.exercise,
    this.poseAt,
    this.notes = const <String>[],
    this.date,
  });

  final String title;
  final SessionReport report;

  /// The measurements behind the report, which find the repetition that shows
  /// a focus point. A stored report has none.
  final MovementComparison? comparison;
  final MotionReportPlayback? playback;

  /// With [poseAt], shows the main focus point as a picture. Both are null
  /// for a stored report, because poses are never kept.
  final MotionExerciseDefinition? exercise;
  final List<Offset>? Function(int atMs)? poseAt;

  /// Facts about the video that affect how far to trust the result.
  final List<String> notes;

  /// When the exercise was done, for an earlier result.
  final DateTime? date;

  /// Buttons at the end of the page.
  final Widget actions;

  @override
  State<MotionReportPage> createState() => _MotionReportPageState();
}

class _MotionReportPageState extends State<MotionReportPage> {
  final GlobalKey _compare = GlobalKey();

  /// Play a repetition and bring the videos into view.
  void _show(int index) {
    final MotionReportPlayback? playback = widget.playback;
    final BuildContext? target = _compare.currentContext;
    if (playback == null || target == null) return;
    unawaited(
      Scrollable.ensureVisible(
        target,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      ),
    );
    unawaited(playback.showRepetition(index));
  }

  Widget? _pictureOf(ReportFocus? focus) {
    final MotionExerciseDefinition? exercise = widget.exercise;
    final MovementComparison? comparison = widget.comparison;
    final List<Offset>? guide =
        MotionReferenceLibrary.shared.guidePoses?[exercise?.exerciseId];
    if (focus == null ||
        exercise == null ||
        comparison == null ||
        guide == null ||
        !poseShowsFocus(focus)) {
      return null;
    }
    final int? index = repetitionShowing(focus, comparison);
    if (index == null) return null;
    final List<Offset>? you = widget.poseAt?.call(
      comparison.repetitions[index].peakMs,
    );
    if (you == null) return null;
    return Semantics(
      image: true,
      label: 'Your movement and the guide at the furthest point',
      child: SizedBox(
        height: 210,
        child: MotionPoseCompare(you: you, guide: guide, exercise: exercise),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final SessionReport report = widget.report;
    final MotionReportPlayback? playback = widget.playback;
    final MovementComparison? comparison = widget.comparison;
    const Widget gap = SizedBox(height: AppSpace.section);
    return AppPage(
      title: widget.title,
      body: MotionScreenScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Reveal(
              child: _Verdict(report: report, date: widget.date),
            ),
            for (final String note in widget.notes) MotionReportNote(note),
            if (playback != null) ...<Widget>[
              gap,
              Reveal(
                delay: const Duration(milliseconds: 140),
                child: KeyedSubtree(
                  key: _compare,
                  child: MotionReportCompare(
                    playback: playback,
                    provenanceLabel: report.provenanceLabel,
                  ),
                ),
              ),
            ],
            gap,
            _NextTime(
              report: report,
              repetitionFor: (ReportFocus focus) =>
                  playback == null || comparison == null
                  ? null
                  : repetitionShowing(focus, comparison),
              onShow: _show,
              picture: _pictureOf(report.focusPoints.firstOrNull),
            ),
            gap,
            _Written(report: report),
            gap,
            SectionHeading(
              title: report.repetitions.length == 1
                  ? 'Your repetition'
                  : 'Each repetition',
              description: playback == null
                  ? null
                  : 'Tap one to watch it next to the guide.',
            ),
            const SizedBox(height: AppSpace.tight),
            MotionReportRepetitions(
              report: report,
              current: playback?.current,
              onShow: playback == null ? null : _show,
            ),
            gap,
            _Certainty(report: report),
            gap,
            widget.actions,
          ],
        ),
      ),
    );
  }
}

class _Verdict extends StatelessWidget {
  const _Verdict({required this.report, required this.date});

  final SessionReport report;
  final DateTime? date;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    const Color white = Colors.white;
    final double? score = report.score;
    return HeroSurface(
      seed: 0.6,
      padding: const EdgeInsets.fromLTRB(26, 28, 26, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (date case final DateTime date) ...<Widget>[
            Text(
              MaterialLocalizations.of(context).formatFullDate(date.toLocal()),
              style: text.bodyMedium?.copyWith(color: white),
            ),
            const SizedBox(height: 8),
          ],
          Semantics(
            header: true,
            child: Text(
              report.headline,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.2),
              style: text.headlineLarge?.copyWith(color: white),
            ),
          ),
          if (score != null) ...<Widget>[
            const SizedBox(height: 26),
            Semantics(
              label:
                  'Score ${score.round()} out of 100. ${scoreMeaning(score)}.',
              excludeSemantics: true,
              child: Wrap(
                spacing: 16,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  _RollingScore(score: score.round()),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        'out of 100',
                        style: text.bodyMedium?.copyWith(color: white),
                      ),
                      Text(
                        scoreMeaning(score),
                        style: text.titleMedium?.copyWith(color: white),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'The score looks at the size, pace, and smoothness of every '
              'repetition. At 100, each one matches the guide.',
              style: text.bodyMedium?.copyWith(color: white),
            ),
          ],
        ],
      ),
    );
  }
}

/// Counts up to the score once, when the report opens.
class _RollingScore extends StatelessWidget {
  const _RollingScore({required this.score});

  final int score;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0, end: score.toDouble()),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 900),
    curve: Curves.easeOutCubic,
    builder: (BuildContext context, double value, _) => Text(
      '${value.round()}',
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
      style: Theme.of(context).textTheme.displayLarge?.copyWith(
        color: Colors.white,
        fontSize: 86,
        letterSpacing: -3,
        height: 1,
      ),
    ),
  );
}

/// One quiet fact about the video, beside an information mark.
class MotionReportNote extends StatelessWidget {
  const MotionReportNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            AppIcons.info,
            size: scaledIconSize(context, 20),
            color: context.colors.textSecondary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
}

/// The focus points. The first leads in size, and the second stays plain.
class _NextTime extends StatelessWidget {
  const _NextTime({
    required this.report,
    required this.repetitionFor,
    required this.onShow,
    this.picture,
  });

  final SessionReport report;
  final int? Function(ReportFocus focus) repetitionFor;
  final ValueChanged<int> onShow;

  /// The first focus point as a picture.
  final Widget? picture;

  Widget? _seeIt(ReportFocus focus) {
    final int? index = repetitionFor(focus);
    if (index == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ModernButton(
          text: 'See number ${report.repetitions[index].index}',
          icon: AppIcons.play,
          isOutlined: true,
          onPressed: () => onShow(index),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final AppColors colors = context.colors;
    final ReportFocus? first = report.focusPoints.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SectionHeading(title: 'For next time'),
        const SizedBox(height: AppSpace.tight),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.sheet),
            border: Border.all(color: colors.hairline),
            boxShadow: surfaceShadow(context),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (picture case final Widget picture) ...<Widget>[
                  picture,
                  const SizedBox(height: 20),
                ],
                Text(
                  first?.title ?? 'Do the same again',
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.5),
                  style: text.headlineMedium,
                ),
                const SizedBox(height: 10),
                Text(
                  first?.suggestion ?? 'Nothing needs correcting this time.',
                  style: text.bodyLarge,
                ),
                if (first != null) ?_seeIt(first),
              ],
            ),
          ),
        ),
        for (final ReportFocus focus in report.focusPoints.skip(1))
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 26, 4, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(focus.title, style: text.titleLarge),
                const SizedBox(height: 6),
                Text(focus.suggestion, style: text.bodyLarge),
                ?_seeIt(focus),
              ],
            ),
          ),
      ],
    );
  }
}

/// Every section of the report as text to read.
class _Written extends StatelessWidget {
  const _Written({required this.report});

  final SessionReport report;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(
            'Your feedback',
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.5),
            style: text.headlineMedium,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          report.overview.text,
          style: text.bodyLarge?.copyWith(fontSize: 20, height: 1.45),
        ),
        for (final ReportSection section in report.sections)
          if (section.kind != ReportSectionKind.limits)
            Padding(
              padding: const EdgeInsets.only(top: 26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Semantics(
                    header: true,
                    child: Text(section.title, style: text.titleMedium),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    section.text,
                    style: text.bodyLarge?.copyWith(height: 1.52),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

/// How far to trust the result, in one quiet block.
class _Certainty extends StatelessWidget {
  const _Certainty({required this.report});

  final SessionReport report;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final TextStyle? body = text.bodyMedium?.copyWith(height: 1.5);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(
                report.confidence == ConfidenceLevel.high
                    ? 'The coach could see you clearly'
                    : 'Read these numbers as a rough guide',
                style: text.titleMedium,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${report.confidenceReason} ${report.provenanceLabel}.',
              style: body,
            ),
            for (final ReportSection section in report.sections)
              if (section.kind == ReportSectionKind.limits) ...<Widget>[
                const SizedBox(height: 18),
                Text(section.title, style: text.titleSmall),
                const SizedBox(height: 4),
                Text(section.text, style: body),
              ],
            const SizedBox(height: 18),
            Text('A camera observation is not a diagnosis.', style: body),
          ],
        ),
      ),
    );
  }
}
