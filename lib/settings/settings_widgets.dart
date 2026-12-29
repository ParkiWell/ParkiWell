import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart' show CanvasHeading;
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';

export '../widgets/canvas_rows.dart' show CanvasRow;

/// Widest a settings column grows on an iPad.
const double kSettingsMaxWidth = 640;

/// The scroll view of a settings page.
class SettingsScroll extends StatelessWidget {
  final List<Widget> children;

  const SettingsScroll({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    // The Builder is below AppPage, where the MediaQuery padding includes
    // the floating top bar.
    return Builder(
      builder: (context) => SingleChildScrollView(
        padding: pagePadding(context),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kSettingsMaxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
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
  final Widget? trailing;
  final VoidCallback onTap;

  const ValueRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.value,
    this.trailing,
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
          trailing: trailing,
          // The largest text needs this width for a word like "Appearance".
          chevron: MediaQuery.textScalerOf(context).scale(10) <= 26,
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
    final row = GroupedRow(
      title: title,
      subtitle: subtitle,
      onTap: onChanged == null ? null : () => change(!value),
      chevron: false,
      trailing: usesLargeText(context) ? null : toggle,
    );
    if (!usesLargeText(context)) return MergeSemantics(child: row);
    // Large text needs the full width, so the switch moves below it.
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row,
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.card,
              0,
              AppSpace.card,
              AppSpace.s4,
            ),
            child: toggle,
          ),
        ],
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
    child: CanvasHeading(title: title),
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

/// Shows [message] in place of any message still on screen.
void showSettingsMessage(
  ScaffoldMessengerState messenger,
  String message, {
  Duration duration = const Duration(seconds: 4),
}) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), duration: duration));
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
