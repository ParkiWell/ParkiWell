import 'package:flutter/material.dart';

import 'app_modal.dart';
import 'modern_button.dart';
import 'sheet_frame.dart';
import 'time_wheel.dart';

/// Asks for a time of day. Returns the confirmed time, or null when the sheet is
/// dismissed.
Future<TimeOfDay?> showParkiWellTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  required String title,
  String confirmLabel = 'Set time',
}) => showAppSheet<TimeOfDay>(
  context: context,
  builder: (_) => _TimeSheet(
    initialTime: initialTime,
    title: title,
    confirmLabel: confirmLabel,
  ),
);

class _TimeSheet extends StatefulWidget {
  final TimeOfDay initialTime;
  final String title;
  final String confirmLabel;

  const _TimeSheet({
    required this.initialTime,
    required this.title,
    required this.confirmLabel,
  });

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late TimeOfDay _time = widget.initialTime;

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: widget.title,
      action: FilledButton(
        onPressed: () => Navigator.pop(context, _time),
        child: Text(widget.confirmLabel, textScaler: buttonTextScaler(context)),
      ),
      child: SingleChildScrollView(
        child: TimeWheel(
          value: _time,
          onChanged: (time) => setState(() => _time = time),
        ),
      ),
    );
  }
}
