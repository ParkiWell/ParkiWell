import 'package:flutter/material.dart';

import '../Manage/day_words.dart' show shortDayLabel;
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/date_time_controls.dart';
import 'home_clock.dart';

/// The date and time a dose was taken, each with its own picker. Neither can
/// lead to a time in the future.
class DoseTimeFields extends StatelessWidget {
  final DateTime value;

  /// The earliest day to choose from.
  final DateTime first;

  /// The latest day to choose from. Defaults to today.
  final DateTime? last;
  final ValueChanged<DateTime> onChanged;

  const DoseTimeFields({
    super.key,
    required this.value,
    required this.first,
    required this.onChanged,
    this.last,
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
    final date = await showDatePicker(
      context: context,
      initialDate: value.isBefore(first)
          ? first
          : (value.isAfter(end) ? end : value),
      firstDate: first,
      lastDate: end,
      helpText: 'Date taken',
      cancelText: 'Cancel',
      confirmText: 'Set date',
    );
    if (date != null) _set(date, TimeOfDay.fromDateTime(value));
  }

  Future<void> _pickTime(BuildContext context) async {
    HapticUtils.selectionClick();
    final time = await showParkiWellTimePicker(
      context: context,
      selectedDate: value,
      initialTime: TimeOfDay.fromDateTime(value),
      title: 'Time taken',
    );
    if (time != null) _set(value, time);
  }

  @override
  Widget build(BuildContext context) => GroupedSection(
    children: [
      ParkiWellDateTimeField(
        label: 'Date taken',
        value: shortDayLabel(value, DateTime.now()),
        onTap: () => _pickDate(context),
      ),
      ParkiWellDateTimeField(
        label: 'Time taken',
        value: clockTime(context, value),
        onTap: () => _pickTime(context),
      ),
    ],
  );
}
