import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

/// Scales an icon size with the text size, as SF Symbols do with Dynamic
/// Type, up to 1.6 times [size], so an icon stays in proportion to its
/// label at large text sizes.
double scaledIconSize(BuildContext context, double size) =>
    MediaQuery.textScalerOf(context).scale(size).clamp(size, size * 1.6);

/// Height of the floating top bar below the status bar.
const double kAppTopBarHeight = 64;

/// Widest the content column of a page grows. On an iPad the column, its
/// title, and its dock are centred at this width instead of stretching.
const double kMaxContentWidth = 720;

/// Centres [child] in a column no wider than [maxWidth].
///
/// With [fillHeight] the column takes the full height of the parent, as a
/// page body does. Without it the column keeps the child's own height, as
/// a bar does.
class ContentColumn extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final bool fillHeight;

  const ContentColumn({
    super.key,
    required this.child,
    this.maxWidth = kMaxContentWidth,
    this.fillHeight = true,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth <= maxWidth) return child;
        if (!fillHeight || !box.hasBoundedHeight) {
          return Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: SizedBox(width: maxWidth, child: child),
          );
        }
        return Center(
          child: SizedBox(width: maxWidth, height: box.maxHeight, child: child),
        );
      },
    );
  }
}

/// Height of the band under the top bar where scrolling content fades
/// out. Pages report it to their body as the top [MediaQuery] padding, so
/// [pagePadding] starts content below it.
const double kTopFadeExtent = 20;

/// Places [child] below a floating top bar with a soft fade at its top
/// edge, and reports [kTopFadeExtent] as its top padding.
///
/// The body sits below the bar, not behind it. A focused field or a
/// revealed row therefore comes to rest clear of the title, and content
/// still dissolves before it reaches the bar.
class BelowTopBar extends StatelessWidget {
  final Widget child;

  const BelowTopBar({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(top: kTopFadeExtent),
      ),
      child: EdgeFade(
        top: kTopFadeExtent,
        topLength: kTopFadeExtent,
        child: ContentColumn(child: child),
      ),
    );
  }
}

/// Content padding for a scroll view inside [AppPage] or the tab shell.
///
/// Both hosts report the space under their floating bars through
/// [MediaQuery] padding. A scroll view that adds this padding lets its
/// content pass under the glass and still come to rest clear of it.
EdgeInsets pagePadding(
  BuildContext context, {
  double top = 12,
  double bottom = 40,
  double horizontal = AppSpace.gutter,
}) {
  final inset = MediaQuery.paddingOf(context);
  return EdgeInsets.fromLTRB(
    horizontal + inset.left,
    top + inset.top,
    horizontal + inset.right,
    bottom + inset.bottom,
  );
}

/// The bar that floats over the top of a page: a title and round glass
/// buttons, with no background of its own.
///
/// The host fades scrolling content out under the bar with [EdgeFade], so
/// the title never collides with content and no line crosses the screen.
class AppTopBar extends StatelessWidget {
  final Widget? leading;
  final String title;
  final List<Widget> actions;

  /// A large left-aligned title for a top-level tab. Pushed screens use
  /// the smaller centered title.
  final bool large;
  final Key? titleKey;

  const AppTopBar({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
    this.large = false,
    this.titleKey,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final topInset = MediaQuery.viewPaddingOf(context).top;
    // The bar is fixed height, so its title stops growing at 1.3x. Text at
    // this size is already larger than body text at the largest setting.
    final titleScaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.3);

    final titleText = Semantics(
      header: true,
      child: Text(
        title,
        key: titleKey,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textScaler: titleScaler,
        textAlign: large ? TextAlign.start : TextAlign.center,
        style: large ? textTheme.headlineLarge : textTheme.titleMedium,
      ),
    );

    return Padding(
      padding: EdgeInsets.only(top: topInset),
      child: ContentColumn(
        fillHeight: false,
        child: SizedBox(
          height: kAppTopBarHeight,
          child: Padding(
            padding: EdgeInsets.only(
              left: large ? AppSpace.gutter : 16,
              right: 16,
            ),
            child: large
                ? Row(
                    children: [
                      Expanded(child: titleText),
                      for (final action in actions) ...[
                        const SizedBox(width: 10),
                        action,
                      ],
                    ],
                  )
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      Padding(
                        // Keeps a centered title clear of the buttons on
                        // either side.
                        padding: EdgeInsets.symmetric(
                          horizontal: 58.0 * (actions.length > 1 ? 2 : 1),
                        ),
                        child: titleText,
                      ),
                      Row(
                        children: [
                          ?leading,
                          const Spacer(),
                          for (final action in actions) ...[
                            const SizedBox(width: 10),
                            action,
                          ],
                        ],
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// The frame of a pushed screen: the page canvas, a floating top bar
/// with a glass back button, and an optional glass dock for the primary
/// action.
///
/// [body] receives the bar and dock extents as [MediaQuery] padding. Use
/// [pagePadding] on its scroll view. A [ListView] with no explicit padding
/// applies the same insets by itself.
class AppPage extends StatefulWidget {
  final String title;
  final Widget body;
  final List<Widget> actions;

  /// The primary action, pinned above the home indicator in a glass dock.
  /// The dock moves up with the keyboard.
  final Widget? dock;

  /// Replaces the default pop. Null pops the current route.
  final VoidCallback? onBack;
  final bool showBack;

  /// False keeps the keyboard from resizing the body. The default lets
  /// focused fields stay visible.
  final bool resizeToAvoidBottomInset;

  const AppPage({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.dock,
    this.onBack,
    this.showBack = true,
    this.resizeToAvoidBottomInset = true,
  });

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // The dock rides on top of the keyboard, so the primary action stays
    // reachable while a field has focus.
    final keyboard = widget.resizeToAvoidBottomInset
        ? media.viewInsets.bottom
        : 0.0;
    final keyboardOpen = keyboard > 0;
    final dockGap = keyboardOpen ? 0.0 : media.viewPadding.bottom;

    // The canvas sits behind the whole Scaffold, so its glow runs under
    // the title with no seam.
    return AmbientCanvas(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // With the keyboard open the body stops at the dock, so a focused
        // field is never revealed behind the keyboard.
        extendBody: !keyboardOpen,
        resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kAppTopBarHeight),
          child: AppTopBar(
            title: widget.title,
            leading: widget.showBack
                ? GlassIconButton(
                    icon: AppIcons.back,
                    tooltip: 'Back',
                    onPressed:
                        widget.onBack ?? () => Navigator.of(context).maybePop(),
                  )
                : null,
            actions: widget.actions,
          ),
        ),
        bottomNavigationBar: widget.dock == null
            ? null
            : Padding(
                padding: EdgeInsets.only(bottom: keyboard),
                child: MediaQuery(
                  // Above the keyboard there is no home indicator to clear.
                  data: media.copyWith(
                    viewPadding: media.viewPadding.copyWith(bottom: dockGap),
                  ),
                  child: GlassDock(child: widget.dock!),
                ),
              ),
        body: BelowTopBar(child: widget.body),
      ),
    );
  }
}

/// A group of rows on one solid surface, in the manner of an iOS inset
/// grouped list. Use it for settings, links, and any list of like items.
/// Rows are 76 pixels high or more.
class GroupedSection extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;

  const GroupedSection({
    super.key,
    required this.children,
    this.header,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppRadius.card);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (header != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Semantics(
              header: true,
              child: Text(
                header!,
                // Section headings stop growing where the page title stops,
                // so a section never outranks the page it is on.
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.3),
                style: textTheme.titleLarge,
              ),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: radius,
            border: Border.all(color: colors.hairline),
            boxShadow: surfaceShadow(context),
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Material(
              color: Colors.transparent,
              child: Column(
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: 24,
                        endIndent: 24,
                        color: colors.divider,
                      ),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              footer!,
              style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ),
      ],
    );
  }
}

/// One row of a [GroupedSection]. The whole row is the tap target.
class GroupedRow extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;

  /// Short value shown at the trailing edge, before the chevron.
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  /// Shows a chevron. Defaults to true when the row has [onTap] and no
  /// [trailing] widget.
  final bool? chevron;

  const GroupedRow({
    super.key,
    required this.title,
    this.icon,
    this.iconColor,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.destructive = false,
    this.chevron,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final titleColor = destructive ? colors.error : colors.textPrimary;
    final showChevron = chevron ?? (onTap != null && trailing == null);
    // Above 2x text the leading icon gives its width to the title. The
    // icon only decorates; the title carries the meaning.
    final showIcon =
        icon != null && MediaQuery.textScalerOf(context).scale(10) <= 20;
    // Large text needs the full width for the title, so the value moves
    // below it.
    final stacksValue = MediaQuery.textScalerOf(context).scale(10) > 14;
    final valueText = value == null
        ? null
        : Text(
            value!,
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 2),
            style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          );

    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 76),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
        child: Row(
          children: [
            if (showIcon) ...[
              Icon(
                icon,
                size: scaledIconSize(context, 24),
                color: destructive
                    ? colors.error
                    : iconColor ?? colors.textSecondary,
              ),
              const SizedBox(width: 18),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    // Past 2x a single long word ("Medications") no longer
                    // fits the row and breaks mid-word, so the title stops
                    // growing there.
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 2),
                    style: textTheme.bodyLarge?.copyWith(
                      color: titleColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      // The same cap as the title, so the secondary line
                      // never reads larger than the title.
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 2),
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                        fontSize: 15,
                      ),
                    ),
                  ],
                  if (stacksValue && valueText != null) ...[
                    const SizedBox(height: 4),
                    valueText,
                  ],
                ],
              ),
            ),
            if (!stacksValue && valueText != null) ...[
              const SizedBox(width: 12),
              valueText,
            ],
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
            if (showChevron) ...[
              const SizedBox(width: 6),
              Icon(
                AppIcons.forward,
                size: scaledIconSize(context, 18),
                color: colors.textTertiary,
              ),
            ],
          ],
        ),
      ),
    );

    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
  }
}

/// Height of [SegmentedTabs].
const double kSegmentedTabsHeight = 52;

/// A sliding two-to-four option control in a glass capsule, in place of
/// underlined tabs.
class SegmentedTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  const SegmentedTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    const height = kSegmentedTabsHeight;
    const inset = 4.0;

    return Glass(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final segment = (constraints.maxWidth - inset * 2) / labels.length;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  left: inset + segment * index,
                  top: inset,
                  bottom: inset,
                  width: segment,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: colors.surface,
                      shape: StadiumBorder(
                        side: BorderSide(color: colors.hairline),
                      ),
                      shadows: [
                        BoxShadow(
                          color: colors.shadow.withValues(
                            alpha: context.isDarkMode ? 0.3 : 0.1,
                          ),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(inset),
                  child: Row(
                    children: [
                      for (var i = 0; i < labels.length; i++)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: i == index,
                            label: labels[i],
                            onTap: () => onChanged(i),
                            child: ExcludeSemantics(
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  customBorder: const StadiumBorder(),
                                  onTap: () => onChanged(i),
                                  child: Center(
                                    child: Text(
                                      labels[i],
                                      maxLines: 1,
                                      // The pill has a fixed height, so its
                                      // labels stop growing at 1.3x.
                                      textScaler: MediaQuery.textScalerOf(
                                        context,
                                      ).clamp(maxScaleFactor: 1.3),
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.labelLarge?.copyWith(
                                        color: i == index
                                            ? colors.textPrimary
                                            : colors.textSecondary,
                                        fontWeight: i == index
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
