import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/modern_button.dart';
import 'motion_report_figures.dart';
import 'motion_report_measures.dart' show usesBothSides;

/// The range of every repetition beside the others, with one line for the
/// demonstration.
///
/// The columns show no judgment. A tap on one shows its numbers below the chart,
/// together with the way to it in the video. A repetition that the camera could
/// not measure keeps its place and says why.
class MotionReportRepetitions extends StatefulWidget {
  const MotionReportRepetitions({
    super.key,
    required this.report,
    required this.demonstrationDeg,
    this.onShow,
    this.current,
  });

  final SessionReport report;

  /// The range of the demonstration. Without it the columns show shares of it.
  final int? demonstrationDeg;

  /// Plays one repetition, by its index in the report. Null when there is no
  /// video to show.
  final ValueChanged<int>? onShow;

  /// The repetition that is on screen now.
  final ValueListenable<int?>? current;

  @override
  State<MotionReportRepetitions> createState() =>
      _MotionReportRepetitionsState();
}

/// One counted repetition, with its measurements unless the camera saw too
/// little of it.
typedef _Counted = ({
  int number,
  int? index,
  ReportRepetition? measured,
  String? note,
});

class _MotionReportRepetitionsState extends State<MotionReportRepetitions> {
  /// The number of the repetition that the person chose.
  int? _chosen;

  SessionReport get _report => widget.report;

  List<_Counted> get _all => <_Counted>[
    for (final (int index, ReportRepetition rep) in _report.repetitions.indexed)
      (number: rep.index, index: index, measured: rep, note: null),
    for (final UncomparedRepetition rep in _report.uncompared)
      (number: rep.index, index: null, measured: null, note: rep.note),
  ]..sort((a, b) => a.number.compareTo(b.number));

  double get _scale => (widget.demonstrationDeg ?? 100).toDouble();
  String get _unit => widget.demonstrationDeg == null ? '%' : '°';

  /// The side that moved, in an exercise that switches sides.
  static String? _side(ReportRepetition rep) => switch (rep.side) {
    'left' => 'Left',
    'right' => 'Right',
    _ => null,
  };

  /// Whether left and right could be compared. The report says so only then.
  bool get _comparesSides => <Map<String, num>>[
    for (final ReportSection section in _report.sections) section.evidence,
    for (final ReportFocus focus in _report.focusPoints) focus.evidence,
  ].any((Map<String, num> evidence) => evidence.containsKey('left_deg'));

  String _spoken(_Counted rep) => switch (rep.measured) {
    final ReportRepetition measured => <String>[
      'Repetition ${rep.number}',
      if (_side(measured) case final String side) '$side side',
      '${(measured.rangeRatio * _scale).round()} '
          '${widget.demonstrationDeg == null ? 'percent' : 'degrees'}',
      '${measured.durationS.toStringAsFixed(1)} seconds',
    ].join(', '),
    null => 'Repetition ${rep.number}, not measured',
  };

  @override
  Widget build(BuildContext context) {
    final ValueListenable<int?>? current = widget.current;
    return current == null
        ? _build(context, null)
        : ValueListenableBuilder<int?>(
            valueListenable: current,
            builder: (BuildContext context, int? now, _) =>
                _build(context, now),
          );
  }

  /// [playing] is the index of the repetition in the video. It is marked in the
  /// chart. Only a tap shows numbers below it, because the page would move up and
  /// down under the video if they changed with every repetition.
  Widget _build(BuildContext context, int? playing) {
    final TextTheme text = Theme.of(context).textTheme;
    final List<_Counted> all = _all;
    final int chosen = all.indexWhere((rep) => rep.number == _chosen);
    final int shown = chosen >= 0
        ? chosen
        : playing == null
        ? -1
        : all.indexWhere((rep) => rep.index == playing);
    // An exercise that switches sides names the side of each repetition.
    final bool namesSides = !usesBothSides(_report.exerciseId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        MeasureColumns(
          reference: _scale,
          unit: _unit,
          selected: shown < 0 ? null : shown,
          onSelect: (int index) => setState(() {
            _chosen = _chosen == all[index].number ? null : all[index].number;
          }),
          columns: <MeasureColumn>[
            for (final _Counted rep in all)
              MeasureColumn(
                name: '${rep.number}',
                detail: rep.measured == null || !namesSides
                    ? null
                    : _side(rep.measured!),
                value: rep.measured == null
                    ? null
                    : rep.measured!.rangeRatio * _scale,
                spoken: _spoken(rep),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.s2),
        DashedLineKey(degrees: widget.demonstrationDeg),
        const SizedBox(height: AppSpace.s2),
        if (chosen < 0)
          Text('Tap a repetition for details.', style: text.bodyMedium)
        else
          _Selected(
            rep: all[chosen],
            range: all[chosen].measured == null
                ? null
                : '${(all[chosen].measured!.rangeRatio * _scale).round()}$_unit',
            comparesSides: _comparesSides,
            // In an exercise for both sides, a repetition with one side stands
            // out only among others.
            note:
                all[chosen].note ??
                (!namesSides &&
                        all[chosen].measured!.side != 'both' &&
                        _report.repetitions.any((rep) => rep.side == 'both')
                    ? all[chosen].measured!.note
                    : null),
            onShow: widget.onShow == null || all[chosen].index == null
                ? null
                : () {
                    HapticUtils.lightImpact();
                    widget.onShow!(all[chosen].index!);
                  },
          ),
      ],
    );
  }
}

/// The numbers of the selected repetition.
class _Selected extends StatelessWidget {
  const _Selected({
    required this.rep,
    required this.range,
    required this.comparesSides,
    required this.note,
    required this.onShow,
  });

  final _Counted rep;
  final String? range;
  final bool comparesSides;
  final String? note;
  final VoidCallback? onShow;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ReportRepetition? measured = rep.measured;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('Repetition ${rep.number}', style: text.titleSmall),
          const SizedBox(height: AppSpace.s1),
          if (measured != null)
            FactsLine(<Fact>[
              (AppIcons.range, range!),
              (
                AppIcons.clock,
                '${measured.durationS.toStringAsFixed(1)} seconds',
              ),
              if (comparesSides &&
                  measured.side == 'both' &&
                  measured.leftDeg != null &&
                  measured.rightDeg != null)
                (
                  AppIcons.sides,
                  'Left ${measured.leftDeg!.round()}°, right '
                      '${measured.rightDeg!.round()}°',
                ),
            ]),
          if (note case final String note) ...<Widget>[
            const SizedBox(height: AppSpace.s1),
            Text(note, style: text.bodyMedium),
          ],
          if (onShow case final VoidCallback onShow)
            TextActionButton(
              text: 'Watch this repetition',
              icon: AppIcons.play,
              isInline: true,
              onPressed: onShow,
            ),
        ],
      ),
    );
  }
}
