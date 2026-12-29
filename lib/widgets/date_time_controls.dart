import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';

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
      button: true,
      label: '$label, $value',
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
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
                      runSpacing: 2,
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
                const SizedBox(width: 10),
                Icon(icon, size: 18, color: colors.textTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows a bottom sheet with an hour and minute wheel, and buttons that move
/// the wheel for a hand that cannot scroll it with precision. Returns the
/// confirmed time, or null when the sheet is dismissed.
///
/// With [selectedDate], the sheet rejects a time on that date that is later
/// than now. Without it, every time of day is valid.
Future<TimeOfDay?> showParkiWellTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  DateTime? selectedDate,
  String title = 'Choose time',
}) {
  var pendingTime = initialTime;
  // The wheel has no controller, so a button press builds a new wheel that
  // starts at the new time.
  var wheelStart = initialTime;
  var wheelBuild = 0;
  final day = selectedDate ?? DateTime.now();

  DateTime candidateFor(TimeOfDay time) =>
      DateTime(day.year, day.month, day.day, time.hour, time.minute);

  bool isFuture(TimeOfDay time) =>
      selectedDate != null && candidateFor(time).isAfter(DateTime.now());

  return showModalBottomSheet<TimeOfDay>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    clipBehavior: Clip.antiAlias,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setSheetState) {
          final colors = context.colors;
          final textTheme = Theme.of(context).textTheme;
          final futureSelection = isFuture(pendingTime);

          Widget nudge(String label, int minutes) => Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(64, AppSpace.control),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () {
                HapticUtils.selectionClick();
                final total =
                    (pendingTime.hour * 60 + pendingTime.minute + minutes) %
                    (24 * 60);
                setSheetState(() {
                  pendingTime = TimeOfDay(
                    hour: total ~/ 60,
                    minute: total % 60,
                  );
                  wheelStart = pendingTime;
                  wheelBuild += 1;
                });
              },
              child: Text(label, textAlign: TextAlign.center),
            ),
          );

          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.gutter,
                12,
                AppSpace.gutter,
                AppSpace.tight,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 5,
                      decoration: BoxDecoration(
                        color: colors.border,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Semantics(
                    header: true,
                    child: Text(title, style: textTheme.headlineSmall),
                  ),
                  const SizedBox(height: AppSpace.tight),
                  SizedBox(
                    height: 190,
                    child: CupertinoTheme(
                      data: CupertinoThemeData(
                        brightness: Theme.of(context).brightness,
                        textTheme: CupertinoTextThemeData(
                          dateTimePickerTextStyle: textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w400),
                        ),
                      ),
                      child: CupertinoDatePicker(
                        key: ValueKey(wheelBuild),
                        mode: CupertinoDatePickerMode.time,
                        initialDateTime: candidateFor(wheelStart),
                        minuteInterval: 1,
                        use24hFormat: MediaQuery.alwaysUse24HourFormatOf(
                          context,
                        ),
                        onDateTimeChanged: (value) {
                          setSheetState(() {
                            pendingTime = TimeOfDay.fromDateTime(value);
                          });
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      nudge('1 hour earlier', -60),
                      const SizedBox(width: 12),
                      nudge('1 hour later', 60),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      nudge('5 min earlier', -5),
                      const SizedBox(width: 12),
                      nudge('5 min later', 5),
                    ],
                  ),
                  if (futureSelection)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              AppIcons.warning,
                              size: 20,
                              color: colors.error,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Choose a time that has already passed.',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colors.error,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 24),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(64, AppSpace.control),
                    ),
                    onPressed: futureSelection
                        ? null
                        : () => Navigator.pop(sheetContext, pendingTime),
                    child: const Text('Set time'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(64, 52),
                    ),
                    onPressed: () => Navigator.pop(sheetContext),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
