import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart';
import 'app_feedback.dart' show SaveErrorLine;
import 'app_modal.dart';
import 'app_page.dart' show scaledIconSize;
import 'modern_button.dart';
import 'sheet_frame.dart';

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
/// The sheet has a wheel, and buttons for a hand that cannot scroll it with
/// precision. With large text the wheel makes way for the time in large type,
/// because it would catch the drags that scroll the sheet.
///
/// With [selectedDate], the sheet rejects a time on that date that is later
/// than now. Without it, every time of day is valid.
Future<TimeOfDay?> showParkiWellTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  DateTime? selectedDate,
  String title = 'Select a time',
}) => showAppSheet<TimeOfDay>(
  context: context,
  builder: (_) => _TimeSheet(
    initialTime: initialTime,
    selectedDate: selectedDate,
    title: title,
  ),
);

class _TimeSheet extends StatefulWidget {
  final TimeOfDay initialTime;
  final DateTime? selectedDate;
  final String title;

  const _TimeSheet({
    required this.initialTime,
    required this.selectedDate,
    required this.title,
  });

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late final DateTime _day = widget.selectedDate ?? DateTime.now();
  late TimeOfDay _time = widget.initialTime;

  /// The wheel has no controller, so a button press builds a new wheel that
  /// starts at the new time.
  late TimeOfDay _wheelStart = _time;
  int _wheelBuild = 0;

  DateTime _on(TimeOfDay time) =>
      DateTime(_day.year, _day.month, _day.day, time.hour, time.minute);

  bool get _isFuture =>
      widget.selectedDate != null && _on(_time).isAfter(DateTime.now());

  void _move(int minutes) {
    HapticUtils.selectionClick();
    final total = (_time.hour * 60 + _time.minute + minutes) % (24 * 60);
    setState(() {
      _time = _wheelStart = TimeOfDay(hour: total ~/ 60, minute: total % 60);
      _wheelBuild += 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final large = usesLargeText(context);
    // Pinned on a small phone, it would hide the last pair of buttons.
    final cancelScrolls = large || MediaQuery.sizeOf(context).height < 600;
    final time = timeOfDayText(context, _time);
    NudgeButton nudge(String label, String short, int minutes) => NudgeButton(
      label: label,
      shortLabel: short,
      value: time,
      onPressed: () => _move(minutes),
    );

    return SheetFrame(
      title: widget.title,
      showsClose: false,
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            onPressed: _isFuture ? null : () => Navigator.pop(context, _time),
            child: Text('Set time', textScaler: buttonTextScaler(context)),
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
            if (large)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.s3),
                child: Text(
                  time,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.displaySmall,
                ),
              )
            else ...[
              _wheel(context),
              const SizedBox(height: AppSpace.s3),
            ],
            NudgePair(
              nudge('1 hour earlier', '−1 hour', -60),
              nudge('1 hour later', '+1 hour', 60),
            ),
            const SizedBox(height: AppSpace.s3),
            NudgePair(
              nudge('5 minutes earlier', '−5 min', -5),
              nudge('5 minutes later', '+5 min', 5),
            ),
            if (_isFuture)
              const Padding(
                padding: EdgeInsets.only(top: AppSpace.s2),
                child: SaveErrorLine(
                  'This time is in the future. Select an earlier time.',
                ),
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

  Widget _wheel(BuildContext context) => SizedBox(
    height: 190,
    // The rows of the wheel have a fixed height.
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: CupertinoTheme(
        data: CupertinoThemeData(
          brightness: Theme.of(context).brightness,
          textTheme: CupertinoTextThemeData(
            dateTimePickerTextStyle: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w400),
          ),
        ),
        child: CupertinoDatePicker(
          key: ValueKey(_wheelBuild),
          mode: CupertinoDatePickerMode.time,
          initialDateTime: _on(_wheelStart),
          use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
          onDateTimeChanged: (value) =>
              setState(() => _time = TimeOfDay.fromDateTime(value)),
        ),
      ),
    ),
  );
}

class _CancelButton extends StatelessWidget {
  const _CancelButton();

  @override
  Widget build(BuildContext context) =>
      TextActionButton(text: 'Cancel', onPressed: () => Navigator.pop(context));
}

/// A button that moves a date or a time by one step.
class NudgeButton extends StatelessWidget {
  final String label;

  /// Shown with large text, where [label] would take three lines.
  final String shortLabel;

  /// What the picker now shows. A screen reader speaks it after each press.
  final String value;

  /// Null at the first or the last valid value.
  final VoidCallback? onPressed;

  const NudgeButton({
    super.key,
    required this.label,
    required this.shortLabel,
    required this.value,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final large = usesLargeText(context);
    final text = Text(
      large ? shortLabel : label,
      semanticsLabel: label,
      textAlign: TextAlign.center,
      maxLines: large ? 1 : null,
      textScaler: buttonTextScaler(context),
    );
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.all(AppSpace.s2),
      ),
      onPressed: onPressed,
      child: Semantics(
        value: value,
        // A short label stays on one line. On the smallest phone it gives up
        // some of its size for that.
        child: large ? FittedBox(fit: BoxFit.scaleDown, child: text) : text,
      ),
    );
  }
}

/// The two directions of one step, side by side and of one height.
class NudgePair extends StatelessWidget {
  final Widget earlier;
  final Widget later;

  const NudgePair(this.earlier, this.later, {super.key});

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: earlier),
        const SizedBox(width: AppSpace.s3),
        Expanded(child: later),
      ],
    ),
  );
}
