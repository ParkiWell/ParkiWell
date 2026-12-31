import 'package:flutter/material.dart';

import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import 'settings_widgets.dart';
import 'theme_preview.dart';

/// The saved choice.
AppearanceChoice currentAppearance() {
  final singleton = Singleton();
  if (!singleton.hasExplicitTheme) return AppearanceChoice.system;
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
      case AppearanceChoice.system:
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
    // Beyond this text size three labels no longer fit side by side.
    final stacked = usesLargeText(context);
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
          if (stacked)
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpace.tight),
              tiles[i],
            ]
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpace.s3),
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
    final textTheme = Theme.of(context).textTheme;
    final detail = choice.detail;
    final words = Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        WholeWordText(
          choice.label,
          style: textTheme.bodyLarge?.copyWith(
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
        if (detail != null)
          wide
              ? WholeWordText(detail, style: textTheme.bodyMedium)
              : Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium,
                ),
      ],
    );

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: [choice.label, ?detail].join(', '),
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
                    Expanded(child: words),
                    const SizedBox(width: 12),
                    mark,
                  ],
                )
              : Column(
                  children: [
                    AspectRatio(aspectRatio: 0.6, child: preview),
                    const SizedBox(height: 12),
                    mark,
                    const SizedBox(height: AppSpace.s2),
                    words,
                  ],
                ),
        ),
      ),
    );
  }
}
