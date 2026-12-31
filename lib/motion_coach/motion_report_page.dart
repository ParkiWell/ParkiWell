import 'dart:async';

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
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
import 'motion_report_launcher.dart';
import 'motion_report_measures.dart';
import 'motion_report_playback.dart';
import 'motion_report_repetitions.dart';
import 'motion_score.dart';
import 'motion_session_history.dart';

/// The report on one exercise, in the order of the questions that a person has:
/// what they completed, how it went, what stood out, what they could try next,
/// how it looked beside the guide, and how it was before. The remaining
/// measurements and the match score are in closed rows under "Details". A block
/// without content is absent.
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
    this.poseAt,
    this.notes = const <String>[],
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

  /// With [poseAt], shows the main focus point as a picture. A stored report has
  /// neither, because poses are never kept.
  final MotionExerciseDefinition? exercise;
  final List<Offset>? Function(int atMs)? poseAt;

  /// Facts about the video that affect how far to trust the result.
  final List<String> notes;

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
  late ReportFindings _findings = ReportFindings(widget.report);

  @override
  void didUpdateWidget(MotionReportPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report != widget.report) {
      _findings = ReportFindings(widget.report);
    }
  }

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

  void _openEarlier(MotionSessionRecord record) {
    HapticUtils.lightImpact();
    unawaited(widget.playback?.pause());
    unawaited(openStoredSession(context, record, history: widget.history));
  }

  /// The person at the peak of the repetition that shows [focus], over the
  /// guide. Null where a picture from the front would show no difference.
  Widget? _pictureOf(ReportFocus? focus) {
    final MotionExerciseDefinition? exercise = widget.exercise;
    final MovementComparison? comparison = widget.comparison;
    if (focus == null ||
        exercise == null ||
        comparison == null ||
        !poseShowsFocus(focus)) {
      return null;
    }
    final int? index = repetitionShowing(focus, comparison);
    if (index == null) return null;
    final RepetitionComparison rep = comparison.repetitions[index];
    final List<Offset>? you = widget.poseAt?.call(rep.peakMs);
    final List<Offset>? guide = you == null ? null : guideToShow(exercise, you);
    if (you == null || guide == null) return null;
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
            ),
          ),
        ),
        const SizedBox(height: AppSpace.s2),
        Text(
          'This is repetition ${rep.index} at its farthest point. The arrows '
          "point to the guide's position.",
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final SessionReport report = widget.report;
    final MotionReportPlayback? playback = widget.playback;
    final MovementComparison? comparison = widget.comparison;
    final ReportFocus? focus = _findings.focus;
    final List<MotionMeasure> noticed = _findings.noticed;
    final String? change = _change;
    final int? shown = focus == null || playback == null || comparison == null
        ? null
        : repetitionShowing(focus, comparison);
    final String exerciseId = widget.record.steps.first.exerciseId;
    return AppPage(
      title: 'Exercise report',
      body: MotionScreenScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Reveal(
              child: _Summary(
                exercise: widget.title,
                report: report,
                record: widget.record,
              ),
            ),
            for (final String note in <String>[
              ?_reliability(report),
              ...widget.notes,
            ])
              MotionReportNote(note),
            if (change != null || _findings.main.isNotEmpty)
              _Block(
                title: 'How it went',
                children: <Widget>[
                  if (change != null) Text(change, style: text.bodyLarge),
                  if (change != null && _findings.main.isNotEmpty)
                    const SizedBox(height: AppSpace.s6),
                  MotionMeasures(_findings.main),
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.s4),
                    child: Text(
                      report.provenance == ReferenceProvenance.measuredFootage
                          ? 'The guide was measured from a video demonstration '
                                'of this exercise.'
                          : 'The guide for this exercise is an estimate.',
                      style: text.bodyMedium,
                    ),
                  ),
                ],
              ),
            if (noticed.isNotEmpty)
              _Block(
                title: 'What Motion Coach noticed',
                children: <Widget>[
                  for (final (int index, MotionMeasure measure)
                      in noticed.indexed) ...<Widget>[
                    if (index > 0) const SizedBox(height: AppSpace.s4),
                    // A sentence names its subject. Values alone do not.
                    MotionMeasureView(measure, showTitle: measure.text.isEmpty),
                  ],
                ],
              ),
            // Limited data cannot show that nothing needs to change, and the
            // note above already gives the reason. An earlier report can hold
            // advice that is no longer supported.
            if (focus != null ||
                report.focusPoints.isEmpty &&
                    report.confidence == ConfidenceLevel.high)
              _Block(
                title: 'For next time',
                children: <Widget>[
                  _Suggestion(
                    advice: _advice,
                    picture: _pictureOf(focus),
                    number: shown == null
                        ? null
                        : report.repetitions[shown].index,
                    onShow: () => _show(shown!),
                  ),
                ],
              )
            else if (report.repetitions.isEmpty && widget.exercise != null)
              _Block(
                title: 'For next time',
                children: <Widget>[
                  Text(
                    'Keep ${partsInView(widget.exercise!)} in view, with light '
                    'in front of you.',
                    style: text.bodyLarge,
                  ),
                ],
              ),
            if (playback != null || widget.onShare != null)
              _Block(
                key: _compare,
                title: playback == null
                    ? 'Your video'
                    : 'Compare with the guide',
                children: <Widget>[
                  _Video(playback: playback, onShare: widget.onShare),
                ],
              ),
            ListenableBuilder(
              listenable: widget.history,
              builder: (BuildContext context, _) => _Earlier(
                sessions: widget.history.sessionsBefore(
                  widget.record,
                  exerciseId,
                ),
                onOpen: _openEarlier,
              ),
            ),
            _Block(
              title: 'Details',
              children: <Widget>[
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
                    if (_findings.others.isNotEmpty)
                      MotionDisclosure.titled(
                        'More measurements',
                        child: MotionMeasures(_findings.others),
                      ),
                    MotionDisclosure.titled(
                      'Match score',
                      child: MotionScoreDetails(
                        score: widget.record.overallScore,
                        isApproximate:
                            report.confidence != ConfidenceLevel.high,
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
              ],
            ),
            const SizedBox(height: AppSpace.section),
            widget.actions,
            const SizedBox(height: AppSpace.s6),
            Text(
              'These results are not a diagnosis. $comfortSentence',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  /// The one thing to try next. "A little higher" beside half of the guide's
  /// range needs a word on why it asks for no more.
  String get _advice => switch (_findings.focus) {
    null =>
      'No specific suggestions this time. Stay with a range and pace that '
          'feel comfortable.',
    ReportFocus(code: 'range', :final String tip) =>
      "$tip A small increase is enough. You don't need to match the guide's "
          'full range.',
    ReportFocus(:final String tip) => tip,
  };

  /// Why the results are limited, or null when they are not.
  String? _reliability(SessionReport report) {
    final int counted = widget.record.completedRepetitions;
    if (report.uncompared.isNotEmpty) {
      return uncomparedText(
        hidden: counted - report.repetitions.length,
        counted: counted,
        part: <String?>{
          for (final UncomparedRepetition rep in report.uncompared) rep.part,
        }.singleOrNull,
      );
    }
    final int measured = report.repetitions.length;
    if (measured < counted) {
      final Map<String, num> limits = <String, num>{
        for (final ReportSection section in report.sections)
          if (section.kind == ReportSectionKind.limits) ...section.evidence,
      };
      return 'All $counted repetitions count. Motion Coach could compare '
          '$measured of them with the guide. '
          '${leftOutReason(limits, count: counted - measured)}';
    }
    return report.confidence == ConfidenceLevel.high
        ? null
        : report.confidenceReason;
  }

  /// How the session compares with the person's own earlier ones.
  String? get _change {
    final MotionSessionStep step = widget.record.steps.first;
    final RangeComparison? change = widget.history.rangeComparedWithEarlier(
      widget.record,
      step,
    );
    return change == null
        ? null
        : rangeChangeText(change, exercise: exercisePlural(step.exerciseId));
  }
}

/// One question of the page with its answer.
class _Block extends StatelessWidget {
  const _Block({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      const SizedBox(height: AppSpace.section),
      SectionHeading(title: title),
      const SizedBox(height: AppSpace.heading),
      ...children,
    ],
  );
}

/// What the person did.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.exercise,
    required this.report,
    required this.record,
  });

  final String exercise;
  final SessionReport report;
  final MotionSessionRecord record;

  static String _duration(int seconds) {
    final int minutes = seconds ~/ 60;
    final int rest = seconds % 60;
    return <String>[
      if (minutes > 0) counted(minutes, 'minute'),
      if (rest > 0 || minutes == 0) counted(rest, 'second'),
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final num? seconds = report.overview.evidence['duration_s'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: WholeWordText(
            repetitionsCompleted(record.completedRepetitions),
            style: text.headlineLarge,
          ),
        ),
        const SizedBox(height: AppSpace.s1),
        WholeWordText(exercise, style: text.titleLarge),
        const SizedBox(height: AppSpace.s1),
        FactsLine(<Fact>[
          (AppIcons.calendar, recordTimeLabel(context, record)),
          if (seconds != null) (AppIcons.clock, _duration(seconds.round())),
        ]),
      ],
    );
  }
}

/// The last sessions with the same exercise. A row opens the result of one.
class _Earlier extends StatelessWidget {
  const _Earlier({required this.sessions, required this.onOpen});

  final List<EarlierSession> sessions;
  final ValueChanged<MotionSessionRecord> onOpen;

  @override
  Widget build(BuildContext context) => sessions.isEmpty
      ? const SizedBox.shrink()
      : _Block(
          title: 'Earlier results',
          children: <Widget>[
            GroupedSection(
              children: <Widget>[
                for (final EarlierSession session in sessions)
                  GroupedRow(
                    title: recordTimeLabel(context, session.record),
                    subtitle: <String>[
                      counted(session.repetitions, 'repetition'),
                      if (session.rangePercent case final int percent)
                        "$percent% of the guide's range",
                    ].join('\n'),
                    onTap: () => onOpen(session.record),
                  ),
              ],
            ),
          ],
        );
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
    required this.advice,
    required this.picture,
    required this.number,
    required this.onShow,
  });

  final String advice;
  final Widget? picture;

  /// The repetition in the video that shows what the advice is about, by its
  /// place in the session. Null without a video.
  final int? number;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final Widget words = Text(advice, style: text.bodyLarge);
    if (picture == null && number == null) return words;
    return DecoratedBox(
      // A card with a button stands off the page.
      decoration: number == null
          ? surfaceDecoration(context)
          : raisedDecoration(context),
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            words,
            if (picture case final Widget picture) ...<Widget>[
              const SizedBox(height: AppSpace.s4),
              picture,
            ],
            if (number case final int number) ...<Widget>[
              const SizedBox(height: AppSpace.s4),
              ModernButton(
                text: 'Watch repetition $number',
                icon: AppIcons.play,
                isOutlined: true,
                onPressed: onShow,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The video beside the guide, and the one chance to keep it. Going back deletes
/// the file, so the offer stands where the video is.
class _Video extends StatelessWidget {
  const _Video({required this.playback, required this.onShare});

  final MotionReportPlayback? playback;
  final ValueChanged<Rect?>? onShare;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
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
        WholeWordText(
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
