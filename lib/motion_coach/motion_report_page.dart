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
import 'motion_coach_layout.dart';
import 'motion_disclosure.dart';
import 'motion_exercise_catalog.dart';
import 'motion_feedback_copy.dart';
import 'motion_pose_compare.dart';
import 'motion_report_actions.dart';
import 'motion_report_compare.dart';
import 'motion_report_evidence.dart';
import 'motion_report_playback.dart';
import 'motion_report_repetitions.dart';
import 'motion_score.dart';
import 'motion_session_history.dart';

/// The report on one exercise. It leads with what the person did. How far to
/// trust the measurements follows only when they are limited, then one
/// observation, one optional suggestion, and the video. The measurements and
/// the match score are in closed rows under "Details".
///
/// It serves a video that was just checked, where [playback] is set, and an
/// earlier result from the history, where the video no longer exists.
class MotionReportPage extends StatefulWidget {
  const MotionReportPage({
    super.key,
    required this.title,
    required this.report,
    required this.record,
    required this.history,
    required this.actions,
    this.comparison,
    this.playback,
    this.exercise,
    this.guidePose,
    this.poseAt,
    this.notes = const <String>[],
    this.showsDate = true,
    this.onShare,
  });

  /// Name of the exercise.
  final String title;
  final SessionReport report;

  /// The stored session behind [report], with what the person did.
  final MotionSessionRecord record;

  /// The sessions that this one is compared with.
  final MotionSessionHistory history;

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

  /// False for a video from the library, which can show an earlier day.
  final bool showsDate;

  /// Keeps a recording that is deleted with this page, or null when there is
  /// none.
  final ValueChanged<Rect?>? onShare;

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
    final ReportFocus? focus = report.focusPoints.firstOrNull;
    final (String title, String text)? observation = _observation(report);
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
                record: widget.record,
                showsDate: widget.showsDate,
              ),
            ),
            for (final String note in <String>[
              ?_reliability(report),
              ...widget.notes,
            ])
              MotionReportNote(note),
            if (observation != null) ...<Widget>[
              gap,
              SectionHeading(title: observation.$1),
              const SizedBox(height: AppSpace.heading),
              Text(
                observation.$2,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ],
            // Limited data cannot show that nothing needs to change, and the
            // note above already gives the reason.
            if (focus != null ||
                report.confidence == ConfidenceLevel.high) ...<Widget>[
              gap,
              _Suggestion(
                focus: focus,
                picture: _pictureOf(focus),
                repetition:
                    focus == null || playback == null || comparison == null
                    ? null
                    : repetitionShowing(focus, comparison),
                onShow: _show,
              ),
            ],
            if (playback != null || widget.onShare != null) ...<Widget>[
              gap,
              KeyedSubtree(
                key: _compare,
                child: _Video(playback: playback, onShare: widget.onShare),
              ),
            ],
            gap,
            const SectionHeading(title: 'Details'),
            const SizedBox(height: AppSpace.heading),
            GroupedSection(
              children: <Widget>[
                MotionDisclosure.titled(
                  'Repetitions',
                  child: MotionReportRepetitions(
                    report: report,
                    current: playback?.current,
                    onShow: playback == null ? null : _show,
                  ),
                ),
                if (_measurements(report, observation)
                    case final List<(String, String)> rows when rows.isNotEmpty)
                  MotionDisclosure.titled(
                    'Measurements',
                    child: MotionFacts(rows),
                  ),
                MotionDisclosure.titled(
                  'Movement match score',
                  child: MotionScoreDetails(
                    score: widget.record.overallScore,
                    isApproximate: report.confidence != ConfidenceLevel.high,
                    hasMeasuredReference:
                        report.provenance ==
                        ReferenceProvenance.measuredFootage,
                    previous: widget.history.resultBefore(widget.record),
                  ),
                ),
                MotionDisclosure.titled(
                  'About these results',
                  child: _About(report: report),
                ),
              ],
            ),
            gap,
            widget.actions,
            const SizedBox(height: AppSpace.s6),
            Text(
              'These results are not a diagnosis. Move within a comfortable '
              'range, and stop if you feel pain, dizziness, or discomfort.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  /// Why the results are limited, or null when they are not.
  String? _reliability(SessionReport report) {
    final int counted = widget.record.completedRepetitions;
    final int measured = report.repetitions.length;
    if (measured < counted) {
      final Map<String, num> limits = <String, num>{
        for (final ReportSection section in report.sections)
          if (section.kind == ReportSectionKind.limits) ...section.evidence,
      };
      return '$measured of $counted repetitions could be measured. '
          '${leftOutReason(limits, count: counted - measured)}';
    }
    return report.confidence == ConfidenceLevel.high
        ? null
        : report.confidenceReason;
  }

  /// The one thing to say about this session: how it compares with the
  /// person's own earlier ones, or else the first measurement of the report.
  (String, String)? _observation(SessionReport report) {
    final RangeComparison? change = widget.history.rangeComparedWithEarlier(
      widget.record,
      widget.record.steps.first,
    );
    if (change != null) {
      return (
        'Compared with your earlier sessions',
        rangeChangeText(change, exercise: 'this exercise'),
      );
    }
    const List<ReportSectionKind> order = <ReportSectionKind>[
      ReportSectionKind.sequence,
      ReportSectionKind.steadiness,
      ReportSectionKind.range,
      ReportSectionKind.timing,
    ];
    for (final ReportSectionKind kind in order) {
      for (final ReportSection section in report.sections) {
        if (section.kind == kind) return (section.title, section.text);
      }
    }
    return null;
  }

  /// Everything else that was measured, without what the page already says.
  static List<(String, String)> _measurements(
    SessionReport report,
    (String, String)? observation,
  ) => <(String, String)>[
    for (final ReportFocus focus in report.focusPoints.skip(1))
      (focus.title, focus.suggestion),
    for (final ReportSection section in report.sections)
      if (section.kind != ReportSectionKind.limits &&
          section.text != observation?.$2)
        (section.title, section.text),
  ];
}

/// What the person did.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.exercise,
    required this.report,
    required this.record,
    required this.showsDate,
  });

  final String exercise;
  final SessionReport report;
  final MotionSessionRecord record;
  final bool showsDate;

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
    final num? seconds = report.overview.evidence['duration_s'];
    final MotionSessionStep step = record.steps.first;
    final MotionStepStatus? status = record.statusOf(step);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: WholeWordText(exercise, style: text.headlineLarge),
        ),
        const SizedBox(height: AppSpace.s2),
        MetadataLine(<String>[
          repetitionsDone(step, status),
          if (seconds != null) _duration(seconds.round()),
        ], style: text.titleLarge),
        if (shortfallText(status) case final String reason) ...<Widget>[
          const SizedBox(height: AppSpace.s1),
          Text(reason, style: text.bodyLarge),
        ],
        if (showsDate) ...<Widget>[
          const SizedBox(height: AppSpace.s1),
          Text(
            sessionTimeLabel(context, record.completedAt),
            style: text.bodyMedium,
          ),
        ],
      ],
    );
  }
}

/// Subjects with what was measured about each.
class MotionFacts extends StatelessWidget {
  const MotionFacts(this.facts, {super.key});

  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (int index, (String title, String text))
            in facts.indexed) ...<Widget>[
          if (index > 0) const SizedBox(height: AppSpace.s4),
          Semantics(header: true, child: Text(title, style: theme.titleSmall)),
          const SizedBox(height: AppSpace.s1),
          Text(text, style: theme.bodyLarge),
        ],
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

/// The one optional thing to try next, with its picture.
class _Suggestion extends StatelessWidget {
  const _Suggestion({
    required this.focus,
    required this.picture,
    required this.repetition,
    required this.onShow,
  });

  /// Null when the measurements led to no suggestion.
  final ReportFocus? focus;
  final Widget? picture;

  /// Index of the repetition in the video that shows [focus].
  final int? repetition;
  final ValueChanged<int> onShow;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ReportFocus? focus = this.focus;
    if (focus == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SectionHeading(title: 'No adjustments suggested'),
          const SizedBox(height: AppSpace.heading),
          Text(
            'If comfortable, continue with the same range of motion and pace.',
            style: text.bodyLarge,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SectionHeading(title: 'Suggested focus'),
        const SizedBox(height: AppSpace.heading),
        DecoratedBox(
          // A card with a button stands off the page.
          decoration: repetition == null
              ? surfaceDecoration(context)
              : raisedDecoration(context),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.card),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(focus.title, style: text.headlineSmall),
                if (picture case final Widget picture) ...<Widget>[
                  const SizedBox(height: AppSpace.s4),
                  picture,
                  const SizedBox(height: AppSpace.s2),
                ],
                const SizedBox(height: AppSpace.s2),
                Text(focus.suggestion, style: text.bodyLarge),
                if (repetition case final int index)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.s4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ModernButton(
                        text: 'Review repetition ${index + 1}',
                        icon: AppIcons.play,
                        isOutlined: true,
                        onPressed: () => onShow(index),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The video beside the reference, and the one chance to keep it. Going back
/// deletes the file, so the offer stands where the video is.
class _Video extends StatelessWidget {
  const _Video({required this.playback, required this.onShare});

  final MotionReportPlayback? playback;
  final ValueChanged<Rect?>? onShare;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      SectionHeading(
        title: playback == null ? 'Your video' : 'Video comparison',
      ),
      const SizedBox(height: AppSpace.heading),
      if (playback case final MotionReportPlayback playback)
        MotionReportCompare(playback: playback),
      if (onShare case final ValueChanged<Rect?> onShare) ...<Widget>[
        if (playback != null) const SizedBox(height: AppSpace.s4),
        MotionShareVideoButton(onShare: onShare),
        const SizedBox(height: AppSpace.s2),
        Text(
          motionVideoDeletion,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    ],
  );
}

/// How the measurements were made and what they leave out.
class _About extends StatelessWidget {
  const _About({required this.report});

  final SessionReport report;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          <String>[
            // The page gives the reason above when the results are limited.
            if (report.confidence == ConfidenceLevel.high)
              report.confidenceReason,
            '${report.provenanceLabel}.',
          ].join(' '),
          style: text.bodyLarge,
        ),
        for (final ReportSection section in report.sections)
          if (section.kind == ReportSectionKind.limits) ...<Widget>[
            const SizedBox(height: AppSpace.s4),
            MotionFacts(<(String, String)>[(section.title, section.text)]),
          ],
      ],
    );
  }
}
