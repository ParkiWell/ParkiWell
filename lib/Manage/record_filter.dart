import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/choice_row.dart';
import '../widgets/modern_button.dart' show TextActionButton;
import '../widgets/sheet_frame.dart';

/// A control that shows which records are in view and opens the choices. One that
/// leaves records out looks different from one that shows all of them.
class FilterField extends StatelessWidget {
  final String label;
  final String value;

  /// A second line under [value], such as the strength of a medication.
  final String? detail;
  final VoidCallback onTap;

  /// Whether [value] leaves records out.
  final bool isActive;

  /// False for one line with [value] alone. A screen reader hears [label] all the
  /// same.
  final bool showsLabel;

  const FilterField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.detail,
    this.isActive = false,
    this.showsLabel = true,
  });

  FilterField _withoutLabel() => FilterField(
    key: key,
    label: label,
    value: value,
    detail: detail,
    onTap: onTap,
    isActive: isActive,
    showsLabel: false,
  );

  static TextStyle? _valueStyle(BuildContext context) =>
      Theme.of(context).textTheme.titleSmall;

  static double _iconSize(BuildContext context) => scaledIconSize(context, 18);

  /// Whether each word fits a field that is [width] wide. With [inOneLine], the
  /// whole label and the whole value have to.
  bool _fits(BuildContext context, double width, {required bool inOneLine}) {
    final wanted = MediaQuery.textScalerOf(context);
    final room = width - AppSpace.s4 * 2 - AppSpace.s2 - _iconSize(context);
    return [
      (label, Theme.of(context).textTheme.bodySmall),
      (value, _valueStyle(context)),
    ].every(
      (part) =>
          wholeWordScaler(
            context,
            texts: [inOneLine ? part.$1.replaceAll(' ', '\u00A0') : part.$1],
            style: part.$2,
            width: room,
          ).scale(10) >=
          wanted.scale(10),
    );
  }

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
      label: [label, value, ?detail].join(', '),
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
              constraints: BoxConstraints(minHeight: showsLabel ? 64 : 52),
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
                          if (showsLabel)
                            WholeWordText(label, style: textTheme.bodySmall),
                          WholeWordText(
                            value,
                            style: _valueStyle(context)?.copyWith(
                              color: isActive ? colors.onPrimaryTint : null,
                            ),
                          ),
                          if (detail case final detail?)
                            WholeWordText(detail, style: textTheme.bodyMedium),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpace.s2),
                    Icon(
                      AppIcons.down,
                      size: _iconSize(context),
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

/// Two filters beside each other. One stands below the other with large text, and
/// where the two are too narrow for their words.
class FilterBar extends StatelessWidget {
  final FilterField first;
  final FilterField second;

  /// The width of [first] for each part of [second].
  final double ratio;

  /// Leaves the labels out where one filter stands below the other, so the two
  /// take less of the first view. It is for values that name their subject, such
  /// as "All symptoms".
  final bool dropsLabels;

  const FilterBar({
    super.key,
    required this.first,
    required this.second,
    this.ratio = 1,
    this.dropsLabels = false,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = box.maxWidth - AppSpace.s3;
      final firstWidth = room * ratio / (ratio + 1);
      // Two wide fields of one line take less room than two narrow ones of three
      // or four.
      final inOneLine =
          dropsLabels || MediaQuery.textScalerOf(context).scale(10) > 10;
      if (usesLargeText(context) ||
          !first._fits(context, firstWidth, inOneLine: inOneLine) ||
          !second._fits(context, room - firstWidth, inOneLine: inOneLine)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            dropsLabels ? first._withoutLabel() : first,
            const SizedBox(height: AppSpace.s2),
            dropsLabels ? second._withoutLabel() : second,
          ],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: firstWidth, child: first),
            const SizedBox(width: AppSpace.s3),
            Expanded(child: second),
          ],
        ),
      );
    },
  );
}

/// How many records are in view, and the way back to all of them while a filter
/// leaves some out.
class FilteredCount extends StatelessWidget {
  final String text;

  /// Shows the counts in place of [text], which a screen reader still hears.
  final Widget? figures;

  /// Null without a filter.
  final VoidCallback? onClear;

  const FilteredCount(this.text, {super.key, this.onClear, this.figures});

  @override
  Widget build(BuildContext context) {
    final count = Semantics(
      container: true,
      liveRegion: true,
      label: figures == null ? null : text,
      excludeSemantics: figures != null,
      child:
          figures ?? Text(text, style: Theme.of(context).textTheme.bodyMedium),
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
        return ChoiceRow(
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
