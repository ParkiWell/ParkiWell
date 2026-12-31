import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';

export '../widgets/canvas_rows.dart' show CanvasRow;

/// Widest a settings column grows on an iPad.
const double kSettingsMaxWidth = 640;

/// The scroll view of a settings page.
class SettingsScroll extends StatelessWidget {
  final List<Widget> children;

  /// True for a tab, whose first child is a [TabTitle].
  final bool isTab;

  const SettingsScroll({super.key, required this.children, this.isTab = false});

  @override
  Widget build(BuildContext context) {
    return PageScroll(
      padding: isTab ? pagePadding(context, top: 0) : null,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kSettingsMaxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// A row that shows its current value and opens the page that changes it.
class ValueRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? value;

  /// True for the way to a page that deletes records. The page asks first.
  final bool isDestructive;
  final VoidCallback onTap;

  const ValueRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.value,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    // A count of a few digits fits beside the title at any text size.
    final stacked = value != null && value.length > 3 && usesLargeText(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: GroupedRow(
          title: title,
          subtitle: stacked ? [value, ?subtitle].join('\n') : subtitle,
          value: stacked ? null : value,
          destructive: isDestructive,
          onTap: () {
            HapticUtils.lightImpact();
            onTap();
          },
        ),
      ),
    );
  }
}

/// A row whose whole surface toggles [value]. A null [onChanged] disables
/// the row and its switch together.
///
/// At large text the switch is between the title and the explanation, which can
/// fill a screen by itself.
class SwitchRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const SwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    void change(bool next) {
      HapticUtils.selectionClick();
      onChanged!(next);
    }

    final toggle = Switch.adaptive(
      value: value,
      onChanged: onChanged == null ? null : change,
    );
    final onTap = onChanged == null ? null : () => change(!value);
    if (!usesLargeText(context)) {
      return MergeSemantics(
        child: GroupedRow(
          title: title,
          subtitle: subtitle,
          onTap: onTap,
          chevron: false,
          trailing: toggle,
        ),
      );
    }
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.card,
            vertical: AppSpace.s3,
          ),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WholeWordText(
                  title,
                  style: textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpace.s1),
                toggle,
                if (subtitle case final subtitle?) ...[
                  const SizedBox(height: AppSpace.s1),
                  WholeWordText(subtitle, style: textTheme.bodyMedium),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A problem with its remedy. It announces itself when it appears.
class SettingsNotice extends StatelessWidget {
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  const SettingsNotice({
    super.key,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) => StatusCard(
    title: title,
    lines: [body],
    tone: StatusTone.attention,
    isLive: true,
    leadsWithActions: true,
    actions: [
      if (actionLabel != null)
        ModernButton(
          text: actionLabel!,
          isOutlined: true,
          onPressed: () => onAction?.call(),
        ),
    ],
  );
}

/// A heading on the page, aligned with the headings of a [GroupedSection].
class SettingsHeading extends StatelessWidget {
  final String title;

  const SettingsHeading(this.title, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpace.s1),
    child: SectionHeading(title: title),
  );
}

/// An explanation set straight on the page, above the controls it is about.
class SettingsText extends StatelessWidget {
  final String text;

  const SettingsText(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpace.s1),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.bodyLarge?.copyWith(color: context.colors.textSecondary),
    ),
  );
}

/// The fill of a confirm button whose action removes data.
ButtonStyle destructiveButtonStyle(BuildContext context) {
  return FilledButton.styleFrom(
    backgroundColor: context.colors.error,
    foregroundColor: Theme.of(context).colorScheme.onError,
  );
}

/// Opens [page] with the platform transition.
Future<T?> openSettingsPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));
