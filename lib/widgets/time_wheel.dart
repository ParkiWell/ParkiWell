import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart';
import 'choice_tile.dart';
import 'nudge_buttons.dart';

/// Minutes between two times of the wheel and of the smaller step buttons.
const int kMinuteStep = 5;

/// [time] at the last full step before it, so that it is never later than
/// [time].
DateTime roundedTime(DateTime time) => DateTime(
  time.year,
  time.month,
  time.day,
  time.hour,
  time.minute - time.minute % kMinuteStep,
);

/// Sets a time of day: a wheel in steps of five minutes, two buttons for AM and
/// PM, and under them buttons for a hand that cannot turn a wheel with precision.
///
/// With large text the wheel makes way for the time in large type, because it
/// would catch the drags that scroll the page.
class TimeWheel extends StatefulWidget {
  const TimeWheel({super.key, required this.value, required this.onChanged});

  final TimeOfDay value;
  final ValueChanged<TimeOfDay> onChanged;

  @override
  State<TimeWheel> createState() => _TimeWheelState();
}

class _TimeWheelState extends State<TimeWheel> {
  static const double _rowHeight = 44;

  /// The time that the wheel shows. It has no controller, so a time from
  /// somewhere else builds a new wheel that starts there.
  late TimeOfDay _shown = widget.value;
  late TimeOfDay _start = widget.value;
  int _wheels = 0;

  @override
  void didUpdateWidget(TimeWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value == _shown) return;
    _shown = _start = widget.value;
    _wheels += 1;
  }

  void _turnTo(TimeOfDay time) {
    _shown = time;
    widget.onChanged(time);
  }

  /// The hour of the wheel stays the same, so the wheel does not move.
  void _setHalf(DayPeriod half) {
    if (widget.value.period == half) return;
    HapticUtils.selectionClick();
    final hour = widget.value.hour % 12 + (half == DayPeriod.pm ? 12 : 0);
    _turnTo(widget.value.replacing(hour: hour));
  }

  /// Moves by an hour, or to the next full step of minutes.
  void _move({int hours = 0, int steps = 0}) {
    HapticUtils.selectionClick();
    final TimeOfDay(:hour, :minute) = widget.value;
    final rest = minute % kMinuteStep;
    final minutes = steps == 0
        ? minute
        : steps > 0 || rest == 0
        ? minute - rest + steps * kMinuteStep
        : minute - rest;
    final total = ((hour + hours) * 60 + minutes) % (24 * 60);
    widget.onChanged(TimeOfDay(hour: total ~/ 60, minute: total % 60));
  }

  @override
  Widget build(BuildContext context) {
    final time = timeOfDayText(context, widget.value);
    final hasHalves = !MediaQuery.alwaysUse24HourFormatOf(context);
    final halves = [
      if (hasHalves)
        for (final (label, half) in const [
          ('AM', DayPeriod.am),
          ('PM', DayPeriod.pm),
        ])
          ChoiceTile(
            label: label,
            selected: widget.value.period == half,
            onTap: () => _setHalf(half),
          ),
    ];
    NudgeButton nudge(String label, String short, VoidCallback onPressed) =>
        NudgeButton(
          label: label,
          shortLabel: short,
          value: time,
          onPressed: onPressed,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (usesLargeText(context)) ...[
          Center(
            child: WholeWordText(
              time,
              style: Theme.of(context).textTheme.displaySmall,
            ),
          ),
          const SizedBox(height: AppSpace.s3),
          if (hasHalves) ...[
            ChoiceGrid(columns: 2, minCellWidth: 34, children: halves),
            const SizedBox(height: AppSpace.s3),
          ],
        ] else ...[
          Row(
            children: [
              Expanded(child: _wheel(context)),
              if (hasHalves) ...[
                const SizedBox(width: AppSpace.s3),
                SizedBox(
                  width: 84,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      halves.first,
                      const SizedBox(height: ChoiceGrid.gap),
                      halves.last,
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpace.s2),
        ],
        NudgePair(
          nudge('1 hour earlier', '−1 hour', () => _move(hours: -1)),
          nudge('1 hour later', '+1 hour', () => _move(hours: 1)),
        ),
        const SizedBox(height: AppSpace.s3),
        NudgePair(
          nudge('5 minutes earlier', '−5 min', () => _move(steps: -1)),
          nudge('5 minutes later', '+5 min', () => _move(steps: 1)),
        ),
      ],
    );
  }

  Widget _wheel(BuildContext context) {
    final words = CupertinoLocalizations.of(context);
    final is24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final hours = is24Hour ? 24 : 12;
    // A saved time between two steps stays as it is until it is changed.
    final step = _start.minute % kMinuteStep == 0 ? kMinuteStep : 1;
    String two(int number) => number.toString().padLeft(2, '0');
    return SizedBox(
      // Three rows on the smallest phone, where the button below has to stay
      // near.
      height: MediaQuery.sizeOf(context).height < 600
          ? _rowHeight * 3
          : _rowHeight * 4.2,
      // The rows of the wheel have a fixed height.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: CupertinoTheme(
          data: CupertinoThemeData(
            brightness: Theme.of(context).brightness,
            textTheme: CupertinoTextThemeData(
              pickerTextStyle: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w500),
            ),
          ),
          child: Row(
            key: ValueKey(_wheels),
            children: [
              Expanded(
                child: _WheelColumn(
                  start: _start.hour % hours,
                  isFirst: true,
                  onSelected: (hour) => _turnTo(
                    _shown.replacing(
                      hour: is24Hour
                          ? hour
                          : hour + (_shown.period == DayPeriod.pm ? 12 : 0),
                    ),
                  ),
                  rows: [
                    for (var hour = 0; hour < hours; hour++)
                      if (is24Hour)
                        (two(hour), words.datePickerHourSemanticsLabel(hour))
                      else
                        (
                          '${hour == 0 ? 12 : hour}',
                          words.datePickerHourSemanticsLabel(
                            hour == 0 ? 12 : hour,
                          ),
                        ),
                  ],
                ),
              ),
              Expanded(
                child: _WheelColumn(
                  start: _start.minute ~/ step,
                  isFirst: false,
                  onSelected: (index) =>
                      _turnTo(_shown.replacing(minute: index * step)),
                  rows: [
                    for (var minute = 0; minute < 60; minute += step)
                      (
                        two(minute),
                        words.datePickerMinuteSemanticsLabel(minute),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The hours or the minutes of the wheel. They go on after the last one.
class _WheelColumn extends StatefulWidget {
  const _WheelColumn({
    required this.start,
    required this.rows,
    required this.isFirst,
    required this.onSelected,
  });

  final int start;

  /// What each row shows and what a screen reader says for it.
  final List<(String text, String? label)> rows;

  /// Whether this is the left one of two. The band behind the chosen row goes
  /// through both.
  final bool isFirst;
  final ValueChanged<int> onSelected;

  @override
  State<_WheelColumn> createState() => _WheelColumnState();
}

class _WheelColumnState extends State<_WheelColumn> {
  late final _controller = FixedExtentScrollController(
    initialItem: widget.start,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPicker(
    scrollController: _controller,
    itemExtent: _TimeWheelState._rowHeight,
    looping: true,
    selectionOverlay: CupertinoPickerDefaultSelectionOverlay(
      capStartEdge: widget.isFirst,
      capEndEdge: !widget.isFirst,
    ),
    onSelectedItemChanged: widget.onSelected,
    children: [
      for (final (text, label) in widget.rows)
        Center(child: Text(text, semanticsLabel: label, maxLines: 1)),
    ],
  );
}
