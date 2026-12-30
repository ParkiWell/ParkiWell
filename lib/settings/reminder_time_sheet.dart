import 'package:flutter/cupertino.dart'
    show
        CupertinoDatePicker,
        CupertinoDatePickerMode,
        CupertinoTextThemeData,
        CupertinoTheme,
        CupertinoThemeData;
import 'package:flutter/material.dart';

import '../utils/date_words.dart';
import '../widgets/app_modal.dart';
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';

/// Asks for the default reminder time. Returns null when dismissed.
Future<TimeOfDay?> showReminderTimeSheet(
  BuildContext context,
  TimeOfDay initialTime,
) => showAppSheet<TimeOfDay>(
  context: context,
  builder: (_) => _ReminderTimeSheet(initialTime: initialTime),
);

class _ReminderTimeSheet extends StatefulWidget {
  final TimeOfDay initialTime;

  const _ReminderTimeSheet({required this.initialTime});

  @override
  State<_ReminderTimeSheet> createState() => _ReminderTimeSheetState();
}

class _ReminderTimeSheetState extends State<_ReminderTimeSheet> {
  late TimeOfDay _pending = widget.initialTime;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final today = DateTime.now();

    return SheetFrame(
      title: 'Default reminder time',
      showsClose: false,
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernButton(
            text: 'Set to ${timeOfDayText(context, _pending)}',
            onPressed: () => Navigator.pop(context, _pending),
          ),
          const SizedBox(height: 8),
          TextActionButton(
            text: 'Cancel',
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: SizedBox(
          height: 200,
          child: CupertinoTheme(
            data: CupertinoThemeData(
              brightness: Theme.of(context).brightness,
              textTheme: CupertinoTextThemeData(
                dateTimePickerTextStyle: textTheme.titleLarge,
              ),
            ),
            // The wheel rows have a fixed height, so the numerals stop
            // growing at 1.3x. The button below repeats the chosen time at
            // full size.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                initialDateTime: DateTime(
                  today.year,
                  today.month,
                  today.day,
                  widget.initialTime.hour,
                  widget.initialTime.minute,
                ),
                use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
                onDateTimeChanged: (value) =>
                    setState(() => _pending = TimeOfDay.fromDateTime(value)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
