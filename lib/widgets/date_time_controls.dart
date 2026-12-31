import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'app_feedback.dart' show SaveErrorLine;
import 'app_modal.dart';
import 'app_page.dart' show scaledIconSize;
import 'modern_button.dart';
import 'sheet_frame.dart';
import 'time_wheel.dart';

/// A row that shows one part of a date and time and opens its picker.
///
/// The row draws no surface of its own. It belongs in a `GroupedSection`.
class ParkiWellDateTimeField extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;

  /// Trailing glyph. A row that unfolds in place passes a downward one.
  final IconData icon;

  const ParkiWellDateTimeField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.icon = AppIcons.forward,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      container: true,
      button: true,
      label: '$label, $value',
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpace.row),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.card,
              vertical: 14,
            ),
            child: Row(
              children: [
                Expanded(
                  // The Semantics label above already reads both texts.
                  child: ExcludeSemantics(
                    // The value moves below the label when one line cannot
                    // hold both.
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: AppSpace.hair,
                      children: [
                        Text(label, style: textTheme.bodyLarge),
                        Text(
                          value,
                          style: textTheme.bodyLarge?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.s3),
                Icon(
                  icon,
                  size: scaledIconSize(context, 18),
                  color: colors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for a time of day. Returns the confirmed time, or null when the sheet is
/// dismissed.
///
/// With [selectedDate], the sheet rejects a time on that date that is later
/// than now. Without it, every time of day is valid.
Future<TimeOfDay?> showParkiWellTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  required String title,
  String confirmLabel = 'Set time',
  DateTime? selectedDate,
}) => showAppSheet<TimeOfDay>(
  context: context,
  builder: (_) => _TimeSheet(
    initialTime: initialTime,
    selectedDate: selectedDate,
    title: title,
    confirmLabel: confirmLabel,
  ),
);

/// Said wherever a record cannot have a time that is still to come.
const String futureTimeError =
    'This time is in the future. Choose an earlier time.';

class _TimeSheet extends StatefulWidget {
  final TimeOfDay initialTime;
  final DateTime? selectedDate;
  final String title;
  final String confirmLabel;

  const _TimeSheet({
    required this.initialTime,
    required this.selectedDate,
    required this.title,
    required this.confirmLabel,
  });

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late TimeOfDay _time = widget.initialTime;

  bool get _isFuture => switch (widget.selectedDate) {
    null => false,
    final day => DateTime(
      day.year,
      day.month,
      day.day,
      _time.hour,
      _time.minute,
    ).isAfter(DateTime.now()),
  };

  @override
  Widget build(BuildContext context) {
    // Pinned on a small phone, it would hide the last pair of buttons.
    final cancelScrolls =
        usesLargeText(context) || MediaQuery.sizeOf(context).height < 600;
    return SheetFrame(
      title: widget.title,
      showsClose: false,
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            onPressed: _isFuture ? null : () => Navigator.pop(context, _time),
            child: Text(
              widget.confirmLabel,
              textScaler: buttonTextScaler(context),
            ),
          ),
          if (!cancelScrolls) ...[
            const SizedBox(height: AppSpace.s2),
            const _CancelButton(),
          ],
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TimeWheel(
              value: _time,
              onChanged: (time) => setState(() => _time = time),
            ),
            if (_isFuture)
              const Padding(
                padding: EdgeInsets.only(top: AppSpace.s2),
                child: SaveErrorLine(futureTimeError),
              ),
            if (cancelScrolls) ...[
              const SizedBox(height: AppSpace.s2),
              const _CancelButton(),
            ],
          ],
        ),
      ),
    );
  }
}

class _CancelButton extends StatelessWidget {
  const _CancelButton();

  @override
  Widget build(BuildContext context) =>
      TextActionButton(text: 'Cancel', onPressed: () => Navigator.pop(context));
}
