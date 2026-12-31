import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart';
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

/// Sets a time of day: a wheel in steps of five minutes, and under it buttons
/// for a hand that cannot turn a wheel with precision.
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

  void _turnTo(DateTime at) {
    _shown = TimeOfDay.fromDateTime(at);
    widget.onChanged(_shown);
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
        if (usesLargeText(context))
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s3),
            child: Center(
              child: WholeWordText(
                time,
                style: Theme.of(context).textTheme.displaySmall,
              ),
            ),
          )
        else ...[
          _wheel(context),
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

  Widget _wheel(BuildContext context) => SizedBox(
    // Three rows on the smallest phone, where the button below has to stay near.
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
            dateTimePickerTextStyle: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w500),
          ),
        ),
        child: CupertinoDatePicker(
          key: ValueKey(_wheels),
          mode: CupertinoDatePickerMode.time,
          itemExtent: _rowHeight,
          // The day has no clock change, so every time of it exists.
          initialDateTime: DateTime(2000, 1, 1, _start.hour, _start.minute),
          // A saved time between two steps stays as it is until it is changed.
          minuteInterval: _start.minute % kMinuteStep == 0 ? kMinuteStep : 1,
          use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
          onDateTimeChanged: _turnTo,
        ),
      ),
    ),
  );
}
