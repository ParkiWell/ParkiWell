import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/modern_button.dart' show TextActionButton;
import '../widgets/sheet_frame.dart';
import 'choice_tile.dart';

/// A control that shows which records are in view and opens the choices. One that
/// leaves records out looks different from one that shows all of them.
class FilterField extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;

  /// Whether [value] leaves records out.
  final bool isActive;

  const FilterField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.control),
      side: isActive
          ? BorderSide(color: colors.primary, width: AppEdge.strong)
          : BorderSide(color: colors.border, width: AppEdge.control),
    );
    return Semantics(
      button: true,
      label: '$label, $value',
      child: Material(
        color: isActive ? colors.primaryTint : colors.inputBackground,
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
                          WholeWordText(label, style: textTheme.bodySmall),
                          WholeWordText(
                            value,
                            style: textTheme.titleSmall?.copyWith(
                              color: isActive ? colors.onPrimaryTint : null,
                            ),
                          ),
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

/// How many records are in view, and the way back to all of them while a filter
/// leaves some out.
class FilteredCount extends StatelessWidget {
  final String text;

  /// Null without a filter.
  final VoidCallback? onClear;

  const FilteredCount(this.text, {super.key, this.onClear});

  @override
  Widget build(BuildContext context) {
    final count = Semantics(
      liveRegion: true,
      child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpace.target),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: onClear == null
            ? count
            : AdaptiveRow(
                stackedGap: 0,
                trailing: TextActionButton(
                  text: 'Clear filters',
                  onPressed: onClear,
                ),
                child: count,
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
}) => showAppSheet<FilterOption<T>>(
  context: context,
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
