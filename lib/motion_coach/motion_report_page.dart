import 'dart:async';
import 'dart:math' as math;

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
import 'motion_report_figures.dart';
import 'motion_report_launcher.dart';
import 'motion_report_measures.dart';
import 'motion_report_playback.dart';
import 'motion_report_repetitions.dart';
import 'motion_score.dart';
import 'motion_session_history.dart';

/// Said beside the figures of an exercise whose reference comes from a model and
/// not from a person.
const String estimatedReference =
    'The angles and timing in this demonstration are estimates, so your results '
    'are approximate.';

/// The report on one exercise, in the order of the questions that a person has:
/// what they completed, how far they moved and how it went, what they could try
/// next, what else was measured, how it looked beside the demonstration, and how it was before. The remaining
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
          child: MotionPoseCompare(you: you, guide: guide, exercise: exercise),
        ),
        const SizedBox(height: AppSpace.s2),
        Text(
          'Repetition ${rep.index} at its farthest point. The arrows point to the '
          'position in the demonstration.',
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
            ?_range(context),
            if (_findings.result case final String result) ...<Widget>[
              const SizedBox(height: AppSpace.s4),
              Text(result, style: text.bodyLarge),
            ],
            if (_change case final String change) ...<Widget>[
              const SizedBox(height: AppSpace.s2),
              Text(change, style: text.bodyLarge),
            ],
            for (final String note in <String>[
              ?_reliability(report),
              ...widget.notes,
            ])
              MotionReportNote(note),
            if (focus != null)
              _Block(
                title: 'For next time',
                children: <Widget>[
                  _Suggestion(
                    advice: <String>[
                      if (_findings.observation.isNotEmpty)
                        _findings.observation,
                      // "A little higher" needs a word on why it asks for no
                      // more.
                      focus.code == 'range'
                          ? '${focus.tip} A small increase is enough.'
                          : focus.tip,
                    ],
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
                title: 'Before you try again',
                children: <Widget>[
                  Text(
                    'Keep ${partsInView(widget.exercise!)} in view, with light '
                    'in front of you.',
                    style: text.bodyLarge,
                  ),
                ],
              ),
            ..._measurements(context),
            if (playback != null || widget.onShare != null)
              _Block(
                key: _compare,
                title: playback == null
                    ? 'Your video'
                    : 'Compare with the demonstration',
                children: <Widget>[
                  _Video(
                    playback: playback,
                    demonstrationDeg:
                        widget.record.steps.first.rangeInDegrees?.demonstration,
                    onShare: widget.onShare,
                  ),
                ],
              ),
            ListenableBuilder(
              listenable: widget.history,
              builder: (BuildContext context, _) => _Earlier(
                record: widget.record,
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
                    if (_findings.others.isNotEmpty)
                      MotionDisclosure.titled(
                        'Other measurements',
                        child: MotionMeasures(_findings.others),
                      ),
                    MotionDisclosure.titled(
                      'Match score',
                      child: MotionScoreDetails(
                        score: widget.record.overallScore,
                        isApproximate:
                            report.confidence != ConfidenceLevel.high,
                        hasMeasuredReference: _isMeasured,
                        previous: widget.history.resultBefore(widget.record),
                      ),
                    ),
                    MotionDisclosure.titled(
                      'How this was measured',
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

  bool get _isMeasured =>
      widget.report.provenance == ReferenceProvenance.measuredFootage;

  /// The first figure of the page. The sentences about the session follow it, so
  /// nobody has to read them to see the result.
  Widget? _range(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    if (_measuredRange case (:final int demonstration, :final int you)) {
      return _Block(
        title: 'Range of motion',
        children: <Widget>[
          MeasureBars(<MeasureBar>[
            MeasureBar(label: 'You', value: you.toDouble(), text: '$you°'),
            MeasureBar(
              label: 'Demonstration',
              value: demonstration.toDouble(),
              text: '$demonstration°',
              isReference: true,
            ),
          ]),
          const SizedBox(height: AppSpace.s3),
          Text(
            "You don't need to match the demonstration."
            '${_isMeasured ? '' : ' $estimatedReference'}',
            style: text.bodyMedium,
          ),
        ],
      );
    }
    final int? percent = _findings.rangePercent;
    return percent == null
        ? null
        : _Block(
            title: 'Range of motion',
            children: <Widget>[
              Text(
                '$percent% of the demonstrated range',
                style: text.bodyLarge,
              ),
            ],
          );
  }

  ({int demonstration, int you})? get _measuredRange =>
      widget.report.repetitions.isEmpty
      ? null
      : widget.record.steps.first.rangeInDegrees;

  /// One figure for each other thing that was measured. A figure without a value
  /// is absent, so a short session gets a short page.
  List<Widget> _measurements(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final SessionReport report = widget.report;
    final ({int demonstration, int you})? range = _measuredRange;
    // Older versions measured the sides in another way. Beside a range that lies
    // outside both of them, they would only raise a question.
    final ({num left, num right})? sides = switch (_findings.sides) {
      final measured?
          when range == null ||
              range.you >= math.min(measured.left, measured.right) - 2 &&
                  range.you <= math.max(measured.left, measured.right) + 2 =>
        measured,
      _ => null,
    };
    final ({num you, num demonstration})? pace = _findings.pace;
    Widget note(String words) => Padding(
      padding: const EdgeInsets.only(top: AppSpace.s3),
      child: Text(words, style: text.bodyMedium),
    );
    return <Widget>[
      if (sides != null || _findings.sidesText != null)
        _Block(
          title: 'Left and right',
          children: <Widget>[
            if (sides != null)
              MeasureBars(<MeasureBar>[
                for (final (String label, num value) in <(String, num)>[
                  ('Left', sides.left),
                  ('Right', sides.right),
                ])
                  MeasureBar(
                    label: label,
                    value: value.toDouble(),
                    text: '${value.round()}°',
                  ),
              ]),
            if (_findings.sidesText case final String words)
              sides == null ? Text(words, style: text.bodyLarge) : note(words),
          ],
        ),
      if (report.repetitions.length + report.uncompared.length >= 3 &&
          report.repetitions.isNotEmpty)
        _Block(
          title: 'Each repetition',
          children: <Widget>[
            MotionReportRepetitions(
              report: report,
              demonstrationDeg: range?.demonstration,
              current: widget.playback?.current,
              onShow: widget.playback == null ? null : _show,
            ),
          ],
        ),
      if (pace != null)
        _Block(
          title: 'Pace',
          children: <Widget>[
            Text('Seconds for one repetition', style: text.bodyMedium),
            const SizedBox(height: AppSpace.s2),
            MeasureBars(<MeasureBar>[
              MeasureBar(
                label: 'You',
                value: pace.you.toDouble(),
                text: '${pace.you}',
              ),
              MeasureBar(
                label: 'Demonstration',
                value: pace.demonstration.toDouble(),
                text: '${pace.demonstration}',
                isReference: true,
              ),
            ]),
            if (_findings.phases.length > 1) ...<Widget>[
              const SizedBox(height: AppSpace.s4),
              Text('Your time in each direction', style: text.bodyMedium),
              const SizedBox(height: AppSpace.s1),
              for (final MeasuredValue phase in _findings.phases)
                Padding(
                  // With large text the value stands below its label.
                  padding: EdgeInsets.only(
                    bottom: usesLargeText(context) ? AppSpace.s2 : 0,
                  ),
                  child: MeasuredValueRow(
                    label: Text(phase.label!, style: text.bodyLarge),
                    value: phase.value,
                  ),
                ),
            ],
          ],
        ),
    ];
  }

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
      return '$measured of $counted repetitions were measured. '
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

  /// The parts of a duration, such as 1 minute and 20 seconds.
  static List<(int, String)> _duration(int seconds) {
    final int minutes = seconds ~/ 60;
    final int rest = seconds % 60;
    return <(int, String)>[
      if (minutes > 0) (minutes, minutes == 1 ? 'minute' : 'minutes'),
      if (rest > 0 || minutes == 0) (rest, rest == 1 ? 'second' : 'seconds'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final num? seconds = report.overview.evidence['duration_s'];
    final int count = record.completedRepetitions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: WholeWordText(exercise, style: text.headlineLarge),
        ),
        const SizedBox(height: AppSpace.s1),
        Text(recordTimeLabel(context, record), style: text.bodyMedium),
        const SizedBox(height: AppSpace.s3),
        count == 0
            ? WholeWordText('No repetitions counted', style: text.titleLarge)
            : Wrap(
                spacing: AppSpace.s6,
                runSpacing: AppSpace.s1,
                children: <Widget>[
                  _Figure('$count', count == 1 ? 'repetition' : 'repetitions'),
                  if (seconds != null)
                    ..._duration(
                      seconds.round(),
                    ).map((part) => _Figure('${part.$1}', part.$2)),
                ],
              ),
      ],
    );
  }
}

/// A number and what it counts, on one line.
class _Figure extends StatelessWidget {
  const _Figure(this.number, this.unit);

  final String number;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Text.rich(
      TextSpan(
        text: number,
        style: text.headlineMedium?.copyWith(
          color: context.colors.primary,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
        children: <InlineSpan>[TextSpan(text: ' $unit', style: text.bodyLarge)],
      ),
    );
  }
}

/// The last sessions with the same exercise beside this one, as a chart where
/// two of them can be compared. A row opens the result of one.
class _Earlier extends StatelessWidget {
  const _Earlier({
    required this.record,
    required this.sessions,
    required this.onOpen,
  });

  final MotionSessionRecord record;

  /// The newest first.
  final List<EarlierSession> sessions;
  final ValueChanged<MotionSessionRecord> onOpen;

  @override
  Widget build(BuildContext context) {
    if (sessions.isEmpty) return const SizedBox.shrink();
    final ({int demonstration, int you})? now =
        record.steps.first.rangeInDegrees;
    final List<(DateTime, int)> before = <(DateTime, int)>[
      for (final EarlierSession session in sessions.reversed)
        if (session.rangeDegrees case final int degrees
            when session.record.isDateKnown)
          (session.record.completedAt, degrees),
    ];
    return _Block(
      title: 'Earlier sessions',
      children: <Widget>[
        if (now != null && before.isNotEmpty) ...<Widget>[
          MeasureColumns(
            reference: now.demonstration.toDouble(),
            onSelect: null,
            selected: before.length,
            columns: <MeasureColumn>[
              for (final (DateTime at, int degrees) in before)
                sessionColumn(at, degrees),
              MeasureColumn(
                name: 'This',
                detail: 'session',
                value: now.you.toDouble(),
                spoken: 'This session, ${now.you} degrees',
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s2),
          DashedLineKey(degrees: now.demonstration),
          const SizedBox(height: AppSpace.s4),
        ],
        GroupedSection(
          children: <Widget>[
            for (final EarlierSession session in sessions)
              GroupedRow(
                title: recordTimeLabel(context, session.record),
                subtitle: counted(session.repetitions, 'repetition'),
                onTap: () => onOpen(session.record),
              ),
          ],
        ),
      ],
    );
  }
}

/// Subjects with what was measured about each. Every line of a text is a
/// paragraph of its own.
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
          for (final (int index, String line)
              in text.split('\n').indexed) ...<Widget>[
            if (index > 0) const SizedBox(height: AppSpace.s2),
            Text(line, style: theme.bodyLarge),
          ],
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

  /// What was seen, where the page shows it nowhere else, and what to try.
  final List<String> advice;
  final Widget? picture;

  /// The repetition in the video that shows what the advice is about, by its
  /// place in the session. Null without a video.
  final int? number;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final Widget words = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (int index, String line) in advice.indexed) ...<Widget>[
          if (index > 0) const SizedBox(height: AppSpace.s2),
          Text(line, style: text.bodyLarge),
        ],
      ],
    );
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
                prefersOneLine: true,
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
  const _Video({
    required this.playback,
    required this.demonstrationDeg,
    required this.onShare,
  });

  final MotionReportPlayback? playback;
  final int? demonstrationDeg;
  final ValueChanged<Rect?>? onShare;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      if (playback case final MotionReportPlayback playback)
        MotionReportCompare(
          playback: playback,
          demonstrationDeg: demonstrationDeg,
        ),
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
