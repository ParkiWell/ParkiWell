import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../Manage/choice_tile.dart';
import '../Manage/day_words.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart';
import 'app_modal.dart';
import 'date_time_controls.dart';
import 'modern_button.dart';
import 'settle_touches.dart';
import 'sheet_frame.dart';

/// Asks for a day from [first] to [last], both included. Returns null when the
/// sheet is dismissed.
///
/// A few valid days are a list, and a tap on one is the answer. A longer range
/// lists its last seven days first, because nearly every record belongs to one of
/// them. "Choose another date" then opens a calendar with buttons that move by a
/// day or a week. A calendar needs small numbers, so large text has buttons for a
/// month in its place.
Future<DateTime?> showDayChooser({
  required BuildContext context,
  required String title,
  required DateTime selected,
  required DateTime first,
  required DateTime last,
}) {
  final from = DateUtils.dateOnly(first);
  final to = DateUtils.dateOnly(last);
  final day = DateUtils.dateOnly(selected);
  return showAppSheet<DateTime>(
    context: context,
    builder: (_) => _DaySheet(
      title: title,
      selected: day.isBefore(from) ? from : (day.isAfter(to) ? to : day),
      first: from,
      last: to,
    ),
  );
}

/// Adds calendar days. A day with a clock change is not 24 hours long.
DateTime _addDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

/// The same day of another month, or the last day of a shorter month.
DateTime _addMonths(DateTime day, int months) {
  final month = DateTime(day.year, day.month + months);
  final length = DateUtils.getDaysInMonth(month.year, month.month);
  return DateTime(month.year, month.month, math.min(day.day, length));
}

class _DaySheet extends StatefulWidget {
  final String title;
  final DateTime selected;
  final DateTime first;
  final DateTime last;

  const _DaySheet({
    required this.title,
    required this.selected,
    required this.first,
    required this.last,
  });

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends State<_DaySheet> {
  static const int _listed = 7;

  late DateTime _day = widget.selected;
  bool _showsCalendar = false;

  /// Changes with each step, so the calendar starts at the new day.
  int _steps = 0;

  late final List<DateTime> _recent = [
    for (var i = 0; i < _listed; i++)
      if (_addDays(widget.last, -i) case final day
          when !day.isBefore(widget.first))
        day,
  ];
  bool get _hasMore => _recent.last.isAfter(widget.first);

  void _moveTo(DateTime day) {
    HapticUtils.selectionClick();
    setState(() {
      _day = day;
      _steps += 1;
    });
  }

  @override
  Widget build(BuildContext context) => SettleTouches(
    // "Choose another date" makes room for other controls in its place.
    trigger: _showsCalendar,
    child: _showsCalendar ? _calendar(context) : _list(context),
  );

  Widget _list(BuildContext context) {
    final now = DateTime.now();
    final days = [
      ..._recent,
      if (!_recent.contains(widget.selected)) widget.selected,
    ];
    return SheetFrame(
      title: widget.title,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, day) in days.indexed) ...[
              if (index > 0) const SizedBox(height: AppSpace.s2),
              ChoiceTile(
                label: dayLabel(day, now),
                selected: day == widget.selected,
                onTap: () {
                  HapticUtils.selectionClick();
                  Navigator.pop(context, day);
                },
              ),
            ],
            if (_hasMore) ...[
              const SizedBox(height: AppSpace.s4),
              ModernButton(
                text: 'Choose another date',
                isOutlined: true,
                onPressed: () => setState(() => _showsCalendar = true),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _calendar(BuildContext context) {
    final now = DateTime.now();
    final date = dayLabel(_day, now);
    final textTheme = Theme.of(context).textTheme;
    NudgeButton nudge(String label, String short, DateTime next) {
      final isValid =
          !next.isBefore(widget.first) && !next.isAfter(widget.last);
      return NudgeButton(
        label: label,
        shortLabel: short,
        value: date,
        onPressed: isValid ? () => _moveTo(next) : null,
      );
    }

    return SheetFrame(
      title: widget.title,
      action: ModernButton(
        text: 'Set date',
        onPressed: () => Navigator.pop(context, _day),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WholeWordText(date, style: textTheme.titleLarge),
            const SizedBox(height: AppSpace.s3),
            NudgePair(
              nudge('1 day earlier', '−1 day', _addDays(_day, -1)),
              nudge('1 day later', '+1 day', _addDays(_day, 1)),
            ),
            const SizedBox(height: AppSpace.s3),
            NudgePair(
              nudge('1 week earlier', '−1 week', _addDays(_day, -7)),
              nudge('1 week later', '+1 week', _addDays(_day, 7)),
            ),
            if (usesLargeText(context)) ...[
              const SizedBox(height: AppSpace.s3),
              NudgePair(
                nudge('1 month earlier', '−1 month', _addMonths(_day, -1)),
                nudge('1 month later', '+1 month', _addMonths(_day, 1)),
              ),
            ] else
              CalendarDatePicker(
                key: ValueKey(_steps),
                initialDate: _day,
                firstDate: widget.first,
                lastDate: widget.last,
                onDateChanged: (day) {
                  HapticUtils.selectionClick();
                  setState(() => _day = day);
                },
              ),
          ],
        ),
      ),
    );
  }
}
