import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';

/// Widest a settings column grows on an iPad.
const double kSettingsMaxWidth = 640;

/// Above this text scale a value moves below its label.
bool _stacksValues(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 13;

/// The text scale of a page lead. It is large already, and past 1.5x a long
/// name breaks inside a word.
TextScaler leadScaler(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);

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
    final stacked = value != null && value.length > 3 && _stacksValues(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: GroupedRow(
          title: title,
          subtitle: stacked ? [value, ?subtitle].join('\n') : subtitle,
          value: stacked ? null : value,
          trailing: trailing,
          chevron: true,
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

    return MergeSemantics(
      child: GroupedRow(
        title: title,
        subtitle: subtitle,
        onTap: onChanged == null ? null : () => change(!value),
        trailing: Switch.adaptive(
          value: value,
          onChanged: onChanged == null ? null : change,
        ),
      ),
    );
  }
}

/// A plain row on the page canvas, for reference and account actions.
class CanvasRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool destructive;
  final bool chevron;
  final VoidCallback onTap;

  const CanvasRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
    this.chevron = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.control),
            onTap: () {
              HapticUtils.lightImpact();
              onTap();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w500,
                              color: destructive ? colors.error : null,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 3),
                            Text(subtitle!, style: textTheme.bodyMedium),
                          ],
                        ],
                      ),
                    ),
                    if (chevron) ...[
                      const SizedBox(width: 12),
                      Icon(
                        AppIcons.forward,
                        size: scaledIconSize(context, 18),
                        color: colors.textTertiary,
                      ),
                    ],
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

/// A problem with its remedy. It sits on a tinted panel so it stands out
/// from the white surfaces, and it announces itself when it appears.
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
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            colors.warning.withValues(alpha: 0.05),
            colors.surface,
          ),
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: colors.warning.withValues(alpha: 0.45)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    AppIcons.warning,
                    size: scaledIconSize(context, 24),
                    color: colors.warning,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(title, style: textTheme.titleMedium)),
                ],
              ),
              const SizedBox(height: 8),
              Text(body, style: textTheme.bodyMedium),
              if (actionLabel != null) ...[
                const SizedBox(height: 18),
                OutlinedButton(
                  onPressed: () {
                    HapticUtils.lightImpact();
                    onAction!();
                  },
                  child: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The lead of a settings page: one large line and an optional second one,
/// set straight on the canvas.
class SettingsLead extends StatelessWidget {
  final String title;
  final String? body;

  /// Announces a change of the text, for a status that updates in place.
  final bool live;

  const SettingsLead({
    super.key,
    required this.title,
    this.body,
    this.live = false,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            liveRegion: live,
            child: Text(
              title,
              textScaler: leadScaler(context),
              style: textTheme.headlineMedium,
            ),
          ),
          if (body != null) ...[
            const SizedBox(height: 10),
            Text(
              body!,
              style: textTheme.bodyLarge?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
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
