import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/sheet_frame.dart';
import 'choice_tile.dart';

/// A control that shows which records are in view and opens the choices.
class FilterField extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;

  const FilterField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.control),
      side: BorderSide(color: colors.border, width: 1.2),
    );
    return Semantics(
      button: true,
      label: '$label, $value',
      child: Material(
        color: colors.inputBackground,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: () {
            HapticUtils.selectionClick();
            onTap();
          },
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s4,
                  vertical: AppSpace.s2,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: textTheme.bodySmall),
                          Text(value, style: textTheme.titleSmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpace.s2),
                    Icon(
                      AppIcons.down,
                      size: scaledIconSize(context, 18),
                      color: colors.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FilterOption<T> {
  final T value;
  final String label;
  final String? detail;

  const FilterOption(this.value, this.label, {this.detail});
}

/// Lets the person select one of [options]. Returns null when the sheet is
/// dismissed. The option is returned whole, because its value can be null.
Future<FilterOption<T>?> showFilterSheet<T>(
  BuildContext context, {
  required String title,
  required T? selected,
  required List<FilterOption<T>> options,
}) => showModalBottomSheet<FilterOption<T>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 620),
  builder: (context) => SheetFrame(
    title: title,
    child: ListView.separated(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: options.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.s2),
      itemBuilder: (context, index) {
        final option = options[index];
        return ChoiceTile(
          label: option.label,
          detail: option.detail,
          selected: option.value == selected,
          onTap: () {
            HapticUtils.selectionClick();
            Navigator.of(context).pop(option);
          },
        );
      },
    ),
  ),
);
