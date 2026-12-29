import 'dart:async';

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import 'motion_pose_compare.dart';
import 'motion_exercise_catalog.dart';
import 'motion_coach_layout.dart';
import 'motion_report_compare.dart';
import 'motion_report_evidence.dart';
import 'motion_report_playback.dart';
import 'motion_report_repetitions.dart';
import 'motion_score.dart';

/// The report on one exercise: how it went, what to try next, and then the
/// details behind both.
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
    this.guidePose,
    this.poseAt,
    this.notes = const <String>[],
    this.date,
  });

  /// Name of the exercise.
  final String title;
  final SessionReport report;

  /// The measurements behind the report, which find the repetition that shows
  /// a focus point. A stored report has none.
  final MovementComparison? comparison;
  final MotionReportPlayback? playback;

  /// With [guidePose] and [poseAt], shows the main focus point as a picture.
  /// A stored report has none, because poses are never kept.
  final MotionExerciseDefinition? exercise;
  final List<Offset>? guidePose;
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
    final List<Offset>? guide = widget.guidePose;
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
    final int number = comparison.repetitions[index].index;
    final String caption =
        'Repetition $number at its farthest point.'
        '${posesDiffer(you: you, guide: guide, exercise: exercise) ? ' The arrows point to the reference.' : ''}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ExcludeSemantics(
          child: SizedBox(
            height: 220,
            child: MotionPoseCompare(
              you: you,
              guide: guide,
              exercise: exercise,
              guideLabel: 'Reference',
            ),
          ),
        ),
        const SizedBox(height: AppSpace.s2),
        Text(caption, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final SessionReport report = widget.report;
    final MotionReportPlayback? playback = widget.playback;
    final MovementComparison? comparison = widget.comparison;
    const Widget gap = SizedBox(height: AppSpace.section);
    return AppPage(
      title: 'Session results',
      body: MotionScreenScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Reveal(
              child: _Summary(
                exercise: widget.title,
                report: report,
                date: widget.date,
              ),
            ),
            for (final String note in widget.notes) MotionReportNote(note),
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
            if (playback != null) ...<Widget>[
              gap,
              KeyedSubtree(
                key: _compare,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SectionHeading(title: 'Video comparison'),
                    const SizedBox(height: AppSpace.heading),
                    MotionReportCompare(playback: playback),
                  ],
                ),
              ),
            ],
            gap,
            SectionHeading(
              title: 'Repetitions',
              description: playback == null
                  ? 'Range of motion compared with the reference.'
                  : 'Range of motion compared with the reference. Select a '
                        'repetition to watch it.',
            ),
            const SizedBox(height: AppSpace.heading),
            MotionReportRepetitions(
              report: report,
              current: playback?.current,
              onShow: playback == null ? null : _show,
            ),
            gap,
            _Measurements(report: report),
            gap,
            _About(report: report),
            gap,
            widget.actions,
          ],
        ),
      ),
    );
  }
}

/// How it went: what was completed, the score, and one sentence on it.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.exercise,
    required this.report,
    required this.date,
  });

  final String exercise;
  final SessionReport report;
  final DateTime? date;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double? score = report.score;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(exercise, style: text.headlineLarge),
        ),
        if (date case final DateTime date) ...<Widget>[
          const SizedBox(height: AppSpace.s1),
          Text(sessionTimeLabel(context, date), style: text.bodyMedium),
        ],
        const SizedBox(height: AppSpace.s2),
        Text(report.overview.text, style: text.bodyLarge),
        const SizedBox(height: AppSpace.s6),
        if (score == null)
          Text(report.headline, style: text.bodyLarge)
        else
          MotionScore(
            label: 'Movement score',
            score: score,
            lines: <String>[report.headline, movementScoreMeaning],
          ),
      ],
    );
  }
}

/// One quiet fact about the video, beside an information mark.
class MotionReportNote extends StatelessWidget {
  const MotionReportNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.s4),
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

/// What to try next. The main point has a card and its picture, and a second
/// one stays plain text.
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

  /// A lower score without a focus point has a difference that needs no
  /// advice, such as a slow pace.
  String get _noFocus => (report.score ?? 0) >= 88
      ? 'If comfortable, continue with the same range of motion and pace.'
      : 'The measurements below show how this session compared with the '
            'reference.';

  Widget? _seeIt(ReportFocus focus) {
    final int? index = repetitionFor(focus);
    if (index == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ModernButton(
          text: 'Review rep ${report.repetitions[index].index}',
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
        const SectionHeading(title: 'What to try next'),
        const SizedBox(height: AppSpace.heading),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: colors.hairline),
            boxShadow: surfaceShadow(context),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.card),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  first?.title ?? 'No changes suggested',
                  style: text.headlineSmall,
                ),
                if (picture case final Widget picture) ...<Widget>[
                  const SizedBox(height: AppSpace.s4),
                  picture,
                  const SizedBox(height: AppSpace.s2),
                ],
                const SizedBox(height: AppSpace.s2),
                Text(first?.suggestion ?? _noFocus, style: text.bodyLarge),
                if (first != null) ?_seeIt(first),
              ],
            ),
          ),
        ),
        for (final ReportFocus focus in report.focusPoints.skip(1))
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(focus.title, style: text.titleLarge),
                const SizedBox(height: AppSpace.s2),
                Text(focus.suggestion, style: text.bodyLarge),
                ?_seeIt(focus),
              ],
            ),
          ),
      ],
    );
  }
}

/// The measurements in words, one subject at a time.
class _Measurements extends StatelessWidget {
  const _Measurements({required this.report});

  final SessionReport report;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SectionHeading(title: 'Measurements'),
        for (final (int index, ReportSection section)
            in report.sections
                .where((section) => section.kind != ReportSectionKind.limits)
                .indexed) ...<Widget>[
          SizedBox(height: index == 0 ? AppSpace.heading : AppSpace.s4),
          Semantics(
            header: true,
            child: Text(section.title, style: text.titleSmall),
          ),
          const SizedBox(height: AppSpace.s1),
          Text(section.text, style: text.bodyLarge),
        ],
      ],
    );
  }
}

/// How the measurements were made and how far to trust them.
class _About extends StatelessWidget {
  const _About({required this.report});

  final SessionReport report;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SectionHeading(title: 'About these results'),
        const SizedBox(height: AppSpace.heading),
        Text(
          <String>[
            // The summary already says that the exercise was uncertain.
            if (report.match != ExerciseMatch.unsure) report.confidenceReason,
            '${report.provenanceLabel}.',
          ].join(' '),
          style: text.bodyMedium,
        ),
        for (final ReportSection section in report.sections)
          if (section.kind == ReportSectionKind.limits) ...<Widget>[
            const SizedBox(height: AppSpace.s4),
            Semantics(
              header: true,
              child: Text(section.title, style: text.titleSmall),
            ),
            const SizedBox(height: AppSpace.s1),
            Text(section.text, style: text.bodyMedium),
          ],
        const SizedBox(height: AppSpace.s4),
        Text('This report is not a diagnosis.', style: text.bodyMedium),
      ],
    );
  }
}
