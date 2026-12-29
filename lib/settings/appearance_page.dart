import 'package:flutter/material.dart';

import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import 'settings_widgets.dart';
import 'theme_preview.dart';

/// The saved choice.
AppearanceChoice currentAppearance() {
  final singleton = Singleton();
  if (!singleton.hasExplicitTheme) return AppearanceChoice.automatic;
  return singleton.colorMode == 1
      ? AppearanceChoice.dark
      : AppearanceChoice.light;
}

/// Picks the look of the app. The whole app changes the moment a choice is
/// tapped, so there is nothing to save.
class AppearancePage extends StatefulWidget {
  const AppearancePage({super.key});

  @override
  State<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<AppearancePage> {
  late AppearanceChoice _choice = currentAppearance();

  void _choose(AppearanceChoice choice) {
    if (choice == _choice) return;
    HapticUtils.selectionClick();
    final singleton = Singleton();
    switch (choice) {
      case AppearanceChoice.automatic:
        singleton.useSystemTheme();
      case AppearanceChoice.light:
        singleton.switchColorTheme(false);
      case AppearanceChoice.dark:
        singleton.switchColorTheme(true);
    }
    setState(() => _choice = choice);
  }

  @override
  Widget build(BuildContext context) {
    // Three tiles side by side hold their labels up to this text size.
    // Beyond it each choice takes the full width.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;
    final tiles = [
      for (final choice in AppearanceChoice.values)
        _AppearanceTile(
          choice: choice,
          selected: choice == _choice,
          wide: stacked,
          onTap: () => _choose(choice),
        ),
    ];

    return AppPage(
      title: 'Appearance',
      body: SettingsScroll(
        children: [
          SettingsLead(
            title: switch (_choice) {
              AppearanceChoice.automatic => 'Matches your phone',
              AppearanceChoice.light => 'Always light',
              AppearanceChoice.dark => 'Always dark',
            },
            live: true,
            body: switch (_choice) {
              AppearanceChoice.automatic =>
                'Light or dark, whichever your phone is using.',
              AppearanceChoice.light => 'Bright and clear at any hour.',
              AppearanceChoice.dark => 'Gentle on your eyes in a dim room.',
            },
          ),
          const SizedBox(height: 28),
          if (stacked)
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(height: 14),
              tiles[i],
            ]
          else
            Row(
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(width: 14),
                  Expanded(child: tiles[i]),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _AppearanceTile extends StatelessWidget {
  final AppearanceChoice choice;
  final bool selected;
  final bool wide;
  final VoidCallback onTap;

  const _AppearanceTile({
    required this.choice,
    required this.selected,
    required this.wide,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    final duration = still ? Duration.zero : const Duration(milliseconds: 220);

    final preview = AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: selected ? colors.primary : colors.border.withValues(alpha: 0),
          width: 3,
        ),
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: colors.border.withValues(alpha: 0.5)),
        ),
        child: ThemePreview(choice: choice, radius: 17),
      ),
    );

    final mark = AnimatedSwitcher(
      duration: duration,
      transitionBuilder: (child, animation) =>
          ScaleTransition(scale: animation, child: child),
      child: Icon(
        selected ? AppIcons.checkCircle : AppIcons.circle,
        key: ValueKey<bool>(selected),
        size: 26,
        color: selected ? colors.primary : colors.border,
      ),
    );
    final label = Text(
      choice.label,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2),
      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: choice.label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: wide
              ? Row(
                  children: [
                    SizedBox(width: 84, height: 116, child: preview),
                    const SizedBox(width: 18),
                    Expanded(child: label),
                    const SizedBox(width: 12),
                    mark,
                  ],
                )
              : Column(
                  children: [
                    AspectRatio(aspectRatio: 0.6, child: preview),
                    const SizedBox(height: 12),
                    label,
                    const SizedBox(height: 8),
                    mark,
                  ],
                ),
        ),
      ),
    );
  }
}
