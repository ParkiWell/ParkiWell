import 'package:flutter/material.dart';

import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../widgets/app_page.dart';
import '../widgets/date_time_controls.dart';
import '../widgets/day_chooser.dart';

/// The date and time a dose was taken, each with its own picker. Neither can
/// lead to a time in the future. Another record names the two in its own words.
class DoseTimeFields extends StatelessWidget {
  final DateTime value;

  /// The earliest day to choose from.
  final DateTime first;

  /// The latest day to choose from. Defaults to today.
  final DateTime? last;
  final ValueChanged<DateTime> onChanged;
  final String dateLabel;
  final String timeLabel;

  const DoseTimeFields({
    super.key,
    required this.value,
    required this.first,
    required this.onChanged,
    this.last,
    this.dateLabel = 'Date taken',
    this.timeLabel = 'Time taken',
  });

  void _set(DateTime day, TimeOfDay time) {
    final chosen = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    final now = DateTime.now();
    // The new day can be today, where the time shown so far may be ahead.
    onChanged(chosen.isAfter(now) ? now : chosen);
  }

  Future<void> _pickDate(BuildContext context) async {
    HapticUtils.selectionClick();
    final now = DateTime.now();
    final latest = last;
    final end = latest == null || latest.isAfter(now) ? now : latest;
    final date = await showDayChooser(
      context: context,
      title: dateLabel,
      selected: value,
      first: first,
      last: end,
    );
    if (date != null) _set(date, TimeOfDay.fromDateTime(value));
  }

  Future<void> _pickTime(BuildContext context) async {
    HapticUtils.selectionClick();
    final time = await showParkiWellTimePicker(
      context: context,
      selectedDate: value,
      initialTime: TimeOfDay.fromDateTime(value),
      title: timeLabel,
    );
    if (time != null) _set(value, time);
  }

  /// The two rows alone, for a [GroupedSection] that has other rows too.
  List<Widget> rows(BuildContext context) => [
    ParkiWellDateTimeField(
      label: dateLabel,
      value: shortDayLabel(value, DateTime.now()),
      onTap: () => _pickDate(context),
    ),
    ParkiWellDateTimeField(
      label: timeLabel,
      value: clockTime(context, value),
      onTap: () => _pickTime(context),
    ),
  ];

  @override
  Widget build(BuildContext context) => GroupedSection(children: rows(context));
}
