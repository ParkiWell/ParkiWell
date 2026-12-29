import 'dart:async';

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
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

/// The report on one exercise. The first screen says what was completed, what
/// stood out, and one thing to work on. The video, the measurements, and the
/// method follow.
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
    this.previous,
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

  /// When the exercise was done, or null when that is not known.
  final DateTime? date;

  /// The latest comparable score of the same exercise before this session.
  final ({double score, DateTime completedAt})? previous;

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
            if (_keySections(report) case final List<ReportSection> sections
                when sections.isNotEmpty) ...<Widget>[
              gap,
              const SectionHeading(title: 'Key observations'),
              for (final ReportSection section in sections)
                _Observation(title: section.title, text: section.text),
            ],
            gap,
            _SuggestedFocus(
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
            _Measurements(report: report, previous: widget.previous),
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

/// The measurements that say most at a glance, at most two. They are left out
/// of the measurements further down, so nothing is said twice.
///
/// The focus point covers its own subject, which has no section then.
List<ReportSection> _keySections(SessionReport report) {
  const List<ReportSectionKind> order = <ReportSectionKind>[
    ReportSectionKind.range,
    ReportSectionKind.sequence,
    ReportSectionKind.steadiness,
    ReportSectionKind.sides,
    ReportSectionKind.timing,
    ReportSectionKind.form,
  ];
  return <ReportSection>[
    for (final ReportSectionKind kind in order)
      ...report.sections.where((ReportSection section) => section.kind == kind),
  ].take(2).toList(growable: false);
}

/// What was completed, and the score with what it means.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.exercise,
    required this.report,
    required this.date,
  });

  final String exercise;
  final SessionReport report;
  final DateTime? date;

  static String _duration(int seconds) {
    String count(int value, String unit) =>
        '$value $unit${value == 1 ? '' : 's'}';
    final int minutes = seconds ~/ 60;
    final int rest = seconds % 60;
    return <String>[
      if (minutes > 0) count(minutes, 'minute'),
      if (rest > 0 || minutes == 0) count(rest, 'second'),
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double? score = report.score;
    final int count = report.repetitions.length;
    final num? seconds = report.overview.evidence['duration_s'];
    final bool isCertain = report.confidence == ConfidenceLevel.high;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(exercise, style: text.headlineLarge),
        ),
        const SizedBox(height: AppSpace.s1),
        if (date case final DateTime date)
          Text(sessionTimeLabel(context, date), style: text.bodyMedium),
        const SizedBox(height: AppSpace.s1),
        MetadataLine(<String>[
          count == 1
              ? '1 repetition completed'
              : '$count repetitions completed',
          if (seconds != null) _duration(seconds.round()),
        ], style: text.bodyLarge),
        if (score != null) ...<Widget>[
          const SizedBox(height: AppSpace.s4),
          MotionScore(
            label: isCertain
                ? 'Movement match score'
                : 'Approximate movement match score',
            score: score,
            lines: const <String>[movementScoreMeaning],
          ),
        ],
        if (!isCertain) MotionReportNote(report.confidenceReason),
      ],
    );
  }
}

/// One subject with what was measured about it.
class _Observation extends StatelessWidget {
  const _Observation({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.heading),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(header: true, child: Text(title, style: theme.titleSmall)),
          const SizedBox(height: AppSpace.s1),
          Text(text, style: theme.bodyLarge),
        ],
      ),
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

/// The one thing to work on next, with its picture. A second difference is
/// among the measurements.
class _SuggestedFocus extends StatelessWidget {
  const _SuggestedFocus({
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

  /// Three different reasons for having no focus point. Limited data cannot
  /// show that nothing needs to change, and a lower score can come from a
  /// difference that needs no advice, such as a slow pace.
  (String, String) get _noFocus {
    if (report.confidence != ConfidenceLevel.high) {
      return (
        'Not enough data for a suggestion',
        "There wasn't enough reliable movement data to suggest an adjustment.",
      );
    }
    if ((report.score ?? 0) >= 88) {
      return (
        'No corrections suggested',
        'Your movement was close to the reference movement. If comfortable, '
            'continue with the same range of motion and pace.',
      );
    }
    return (
      'No specific adjustment identified',
      'Some measurements differed from the reference movement, but none of '
          'them led to a suggestion.',
    );
  }

  Widget? _seeIt(ReportFocus focus) {
    final int? index = repetitionFor(focus);
    if (index == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ModernButton(
          text: 'Review repetition ${report.repetitions[index].index}',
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
        const SectionHeading(title: 'Suggested focus'),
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
                Text(first?.title ?? _noFocus.$1, style: text.headlineSmall),
                if (picture case final Widget picture) ...<Widget>[
                  const SizedBox(height: AppSpace.s4),
                  picture,
                  const SizedBox(height: AppSpace.s2),
                ],
                const SizedBox(height: AppSpace.s2),
                Text(first?.suggestion ?? _noFocus.$2, style: text.bodyLarge),
                if (first != null) ?_seeIt(first),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The other measurements in words, one subject at a time.
class _Measurements extends StatelessWidget {
  const _Measurements({required this.report, required this.previous});

  final SessionReport report;
  final ({double score, DateTime completedAt})? previous;

  @override
  Widget build(BuildContext context) {
    final List<ReportSection> above = _keySections(report);
    final List<Widget> rows = <Widget>[
      for (final ReportFocus focus in report.focusPoints.skip(1))
        _Observation(title: focus.title, text: focus.suggestion),
      for (final ReportSection section in report.sections)
        if (section.kind != ReportSectionKind.limits &&
            !above.contains(section))
          _Observation(title: section.title, text: section.text),
      if (previous case final previous?)
        _Observation(
          title: 'Previous session',
          text:
              'Your previous movement match score for this exercise was '
              '${previous.score.round()}/100 '
              '(${sessionTimeLabel(context, previous.completedAt)}).',
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SectionHeading(title: 'Measurements'),
        ...rows,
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
            // The summary gives the reason when the results are approximate.
            if (report.confidence == ConfidenceLevel.high)
              report.confidenceReason,
            '${report.provenanceLabel}.',
            if (report.score != null) movementScoreBasis,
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
