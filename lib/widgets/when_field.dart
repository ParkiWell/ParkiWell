import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import 'app_feedback.dart' show SaveErrorLine;
import 'choice_tile.dart';
import 'day_chooser.dart';
import 'liquid_glass.dart' show surfaceDecoration;
import 'page_scroll.dart' show bringIntoView;
import 'settle_touches.dart';
import 'time_wheel.dart';

/// Said wherever a record cannot have a time that is still to come.
const String futureTimeError =
    'This time is in the future. Choose an earlier time.';

/// When something happened: the likely time with one tap, or another one.
///
/// "Another time" opens the wheel at once, in its place on the page, and what it
/// shows is the answer. The button that saves the record is therefore the only
/// confirmation.
class WhenField extends StatefulWidget {
  const WhenField({
    super.key,
    required this.suggestion,
    required this.value,
    required this.startAt,
    required this.onChanged,
    this.showsDay = true,
    this.readClock = DateTime.now,
  });

  /// The likely time in words, such as "Now" or "8:00 AM".
  final String suggestion;

  /// The other time that the person set. Null while [suggestion] is chosen.
  final DateTime? value;

  /// Where the wheel starts.
  final DateTime Function() startAt;

  /// Reports null when the person goes back to [suggestion].
  final ValueChanged<DateTime?> onChanged;

  /// False on a form that asks for the day itself.
  final bool showsDay;

  final DateTime Function() readClock;

  @override
  State<WhenField> createState() => _WhenFieldState();
}

class _WhenFieldState extends State<WhenField> {
  final _picker = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceGrid(
          columns: 2,
          minCellWidth: 130,
          children: [
            ChoiceTile(
              label: widget.suggestion,
              selected: value == null,
              onTap: () {
                if (value == null) return;
                HapticUtils.selectionClick();
                widget.onChanged(null);
              },
            ),
            ChoiceTile(
              label: 'Another time',
              selected: value != null,
              onTap: () {
                if (value != null) return;
                HapticUtils.selectionClick();
                widget.onChanged(widget.startAt());
                // The wheel is the answer, so it must not open below the screen.
                bringIntoView(() => _picker.currentContext);
              },
            ),
          ],
        ),
        if (value != null)
          SettleTouches(
            child: Padding(
              padding: const EdgeInsets.only(top: ChoiceGrid.gap),
              child: MomentPicker(
                key: _picker,
                value: value,
                showsDay: widget.showsDay,
                readClock: widget.readClock,
                onChanged: widget.onChanged,
              ),
            ),
          ),
      ],
    );
  }
}

/// A day and a time that is over. The chosen moment stands above the wheel in
/// words. The same line says when it is still to come.
class MomentPicker extends StatelessWidget {
  const MomentPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.showsDay = true,
    this.first,
    this.last,
    this.readClock = DateTime.now,
  });

  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  /// See [WhenField.showsDay].
  final bool showsDay;

  /// See [DayField].
  final DateTime? first;
  final DateTime? last;
  final DateTime Function() readClock;

  /// Whether a record can have the time [at].
  static bool isValid(DateTime at, {DateTime? now}) =>
      !at.isAfter(now ?? DateTime.now());

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final now = readClock();
    final isValid = MomentPicker.isValid(value, now: now);
    final moment = '${dayLabel(value, now)} at ${clockTime(context, value)}';
    return DecoratedBox(
      decoration: surfaceDecoration(context),
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showsDay) ...[
              DayField(
                value: value,
                first: first,
                last: last,
                readClock: readClock,
                onChanged: (day) => onChanged(
                  DateTime(
                    day.year,
                    day.month,
                    day.day,
                    value.hour,
                    value.minute,
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.s3),
            ],
            isValid
                ? Semantics(
                    liveRegion: true,
                    child: Text(moment, style: textTheme.titleSmall),
                  )
                : SaveErrorLine(
                    showsDay
                        ? futureTimeError
                        // Nothing else here says which day the time is on.
                        : '$moment is in the future. Choose an earlier time.',
                  ),
            const SizedBox(height: AppSpace.s2),
            TimeWheel(
              value: TimeOfDay.fromDateTime(value),
              onChanged: (time) => onChanged(
                DateTime(
                  value.year,
                  value.month,
                  value.day,
                  time.hour,
                  time.minute,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The day of a record: "Today" and "Yesterday" with one tap, and every other
/// day through the list.
class DayField extends StatelessWidget {
  const DayField({
    super.key,
    required this.value,
    required this.onChanged,
    this.first,
    this.last,
    this.readClock = DateTime.now,
  });

  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  final DateTime Function() readClock;

  /// The first and the last day to choose from. A few days have a tile each.
  /// Without a [last] it is today.
  final DateTime? first;
  final DateTime? last;

  static const int _tiles = 3;

  @override
  Widget build(BuildContext context) {
    final now = readClock();
    final end = last == null || last!.isAfter(now) ? now : last!;
    final start = first ?? DateTime(2000);
    DateTime before(int days) => DateTime(end.year, end.month, end.day - days);
    final hasFew = -daysFrom(end, start) < _tiles;
    final near = [
      for (var i = 0; i < (hasFew ? 1 - daysFrom(end, start) : 2); i++)
        before(i),
    ];
    final isOther = !near.any((day) => DateUtils.isSameDay(day, value));
    void choose(DateTime day) {
      if (DateUtils.isSameDay(day, value)) return;
      HapticUtils.selectionClick();
      onChanged(day);
    }

    return ChoiceGrid(
      columns: 3,
      minCellWidth: 92,
      children: [
        for (final day in near)
          ChoiceTile(
            label: shortDayLabel(day, now),
            selected: DateUtils.isSameDay(day, value),
            onTap: () => choose(day),
          ),
        if (!hasFew)
          ChoiceTile(
            // The month and the day stay together where the label takes two
            // lines.
            label: isOther
                ? shortDayLabel(
                    value,
                    now,
                  ).replaceFirst(RegExp(r' (?=\d+$)'), '\u00A0')
                : 'Another day',
            semanticLabel: isOther
                ? 'Another day, ${dayLabel(value, now)}'
                : null,
            selected: isOther,
            onTap: () async {
              HapticUtils.selectionClick();
              final day = await showDayChooser(
                context: context,
                title: 'Day',
                selected: value,
                first: start,
                last: end,
              );
              if (day != null) choose(day);
            },
          ),
      ],
    );
  }
}
