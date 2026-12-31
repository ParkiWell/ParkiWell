import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'canvas_rows.dart' show rowsShowChevron;
import 'liquid_glass.dart';
import 'page_scroll.dart';
import 'page_title.dart';
import 'settle_touches.dart';

export 'page_scroll.dart' show PageScroll, WholePageSliver;
export 'page_title.dart' show PageTitle;
export 'segmented_tabs.dart' show SegmentedTabs, kSegmentedTabsHeight;

/// Scales an icon size with the text size, as SF Symbols do with Dynamic
/// Type, up to 1.6 times [size], so an icon stays in proportion to its
/// label at large text sizes.
double scaledIconSize(BuildContext context, double size) =>
    MediaQuery.textScalerOf(context).scale(size).clamp(size, size * 1.6);

/// Height of the floating top bar below the status bar. Large text or a long
/// title makes the bar of a page taller.
const double kAppTopBarHeight = 52;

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

/// Space between the top bar and the page. Pages report it to their body as the
/// top [MediaQuery] padding, and [pagePadding] adds it.
const double kTopBarGap = 12;

/// Places [child] below a floating top bar, and reports [kTopBarGap] as its top
/// padding.
///
/// The body sits below the bar, not behind it, so a focused field or a revealed
/// row comes to rest clear of the title. While the page is scrolled, a line marks
/// where it goes under the bar. Without it, a row that is cut there looks broken.
class BelowTopBar extends StatefulWidget {
  final Widget child;

  const BelowTopBar({super.key, required this.child});

  @override
  State<BelowTopBar> createState() => _BelowTopBarState();
}

class _BelowTopBarState extends State<BelowTopBar> {
  final ValueNotifier<bool> _isUnderBar = ValueNotifier(false);

  @override
  void dispose() {
    _isUnderBar.dispose();
    super.dispose();
  }

  bool _follow(ScrollMetrics metrics, int depth) {
    if (depth == 0 && metrics.axis == Axis.vertical) {
      _isUnderBar.value = metrics.pixels > kTopBarGap;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (moved) => _follow(moved.metrics, moved.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (moved) => _follow(moved.metrics, moved.depth),
        child: ContentColumn(
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              MediaQuery(
                data: media.copyWith(
                  padding: media.padding.copyWith(top: kTopBarGap),
                ),
                child: widget.child,
              ),
              Positioned(
                top: 0,
                left: AppSpace.gutter,
                right: AppSpace.gutter,
                child: ValueListenableBuilder(
                  valueListenable: _isUnderBar,
                  child: Divider(
                    height: 1,
                    thickness: 1,
                    color: context.colors.divider,
                  ),
                  builder: (context, isUnderBar, line) => AnimatedOpacity(
                    opacity: isUnderBar ? 1 : 0,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : AppMotion.quick,
                    child: line,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Content padding for a scroll view inside [AppPage] or the tab shell.
///
/// Both hosts report the space under their floating bars through
/// [MediaQuery] padding. A scroll view that adds this padding lets its
/// content pass under the glass and still come to rest clear of it. [PageScroll]
/// adds it by itself.
EdgeInsets pagePadding(
  BuildContext context, {
  double top = AppSpace.s1,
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

/// The bar that floats over the top of a pushed page: a centered title and round
/// glass buttons, with no background of its own.
///
/// The page starts below the bar (see [BelowTopBar]), so the title never collides
/// with content.
class AppTopBar extends StatelessWidget {
  final Widget? leading;
  final String title;
  final List<Widget> actions;

  /// Shows the title of a page only while this is true. The title then never
  /// takes a line of its own, so the bar keeps its height. Null shows it always.
  final ValueListenable<bool>? showsTitle;

  const AppTopBar({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
    this.showsTitle,
  });

  /// The bar stays on screen while the page scrolls, so its title grows less
  /// than the text of the page.
  static const double _maxGrowth = 2;

  /// Width that one round button takes, with its gap.
  static const double _buttonExtent = 58;
  static const double _edge = 16;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.viewPaddingOf(context).top;
    return Padding(
      padding: EdgeInsets.only(top: topInset),
      child: ContentColumn(
        fillHeight: false,
        child: LayoutBuilder(builder: _bar),
      ),
    );
  }

  Widget _title(TextStyle? style, TextScaler scaler, {TextAlign? align}) =>
      title.isEmpty
      ? const SizedBox.shrink()
      : Semantics(
          header: true,
          child: Text(
            title,
            textAlign: align,
            textScaler: scaler,
            style: style,
          ),
        );

  Widget _whenShown(Widget title) {
    final showsTitle = this.showsTitle;
    if (showsTitle == null) return title;
    return ValueListenableBuilder(
      valueListenable: showsTitle,
      builder: (context, shown, title) => AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppMotion.quick,
        child: ExcludeSemantics(excluding: !shown, child: title),
      ),
      child: title,
    );
  }

  Widget _bar(BuildContext context, BoxConstraints box) {
    final style = Theme.of(context).textTheme.titleMedium;
    final scaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: _maxGrowth);
    // Keeps a centered title clear of the buttons on either side.
    final side = _buttonExtent * (actions.length > 1 ? 2 : 1);
    final middle = box.maxWidth - _edge * 2 - side * 2;
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout(maxWidth: math.max(0, middle));
    final fitsBetweenButtons =
        painter.minIntrinsicWidth <= middle &&
        painter.height <= kAppTopBarHeight;
    painter.dispose();

    final buttons = Row(
      children: [
        ?leading,
        const Spacer(),
        for (final action in actions) ...[const SizedBox(width: 10), action],
      ],
    );
    final bar = SizedBox(
      height: kAppTopBarHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _edge),
        child: fitsBetweenButtons
            ? Stack(
                alignment: Alignment.center,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: _whenShown(
                      _title(style, scaler, align: TextAlign.center),
                    ),
                  ),
                  buttons,
                ],
              )
            : buttons,
      ),
    );
    if (fitsBetweenButtons) return bar;

    // A longer title or large text begins beside the Back button. It takes less
    // height there than on a line of its own.
    final beside =
        box.maxWidth - _edge * 2 - _buttonExtent * (actions.length + 1);
    final wrapped = TextPainter(
      text: TextSpan(
        text: title,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout(maxWidth: math.max(0, beside));
    final fitsBeside =
        leading != null &&
        wrapped.minIntrinsicWidth <= beside &&
        wrapped.computeLineMetrics().length <= 2;
    wrapped.dispose();
    if (fitsBeside) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(_edge, 2, _edge, AppSpace.s1),
        child: Row(
          children: [
            leading!,
            const SizedBox(width: 10),
            Expanded(child: _whenShown(_title(style, scaler))),
            for (final action in actions) ...[
              const SizedBox(width: 10),
              action,
            ],
          ],
        ),
      );
    }

    // A page that starts with its title does not need a second one in full.
    if (showsTitle != null) return bar;

    // The longest titles move below the buttons, where they have the full width.
    final width = box.maxWidth - AppSpace.gutter * 2;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.gutter,
            0,
            AppSpace.gutter,
            AppSpace.s2,
          ),
          child: _title(
            style,
            wholeWordScaler(
              context,
              texts: [title],
              style: style,
              width: width,
              scaler: scaler,
            ),
          ),
        ),
      ],
    );
  }
}

/// The title of a tab, as the first line of its page. It scrolls away with the
/// page, so no bar takes height from what follows.
///
/// A tab without section tabs starts its [PageScroll] with this title and
/// `pagePadding(context, top: 0)`. [FloatingTabsView] shows it by itself.
class TabTitle extends StatelessWidget {
  const TabTitle(this.text, {super.key});

  final String text;

  /// Height of the row at ordinary text sizes.
  static const double _minHeight = 48;

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);

  static double heightOf(BuildContext context) {
    final style = Theme.of(context).textTheme.headlineMedium!;
    final line = _scaler(context).scale(style.fontSize!) * style.height!;
    return math.max(_minHeight, line + AppSpace.s3);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: heightOf(context),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        header: true,
        child: Text(
          text,
          softWrap: false,
          textScaler: _scaler(context),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
      ),
    ),
  );
}

/// The frame of a tab: the content column, and the canvas over the status bar, so
/// the clock stays readable while the page scrolls under it.
class TabFrame extends StatelessWidget {
  const TabFrame({super.key, required this.child});

  final Widget child;

  static const double _fade = 6;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).top;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        EdgeFade(
          top: inset + _fade,
          topLength: _fade,
          child: ContentColumn(child: child),
        ),
        // A button that has scrolled under the clock cannot be seen, so it takes
        // no tap there.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: inset,
          child: const AbsorbPointer(),
        ),
      ],
    );
  }
}

/// The size a Scaffold is told to reserve for an [AppTopBar].
///
/// Scaffold uses it as an upper limit and starts the body below the height
/// that the bar really takes. The bar can therefore grow with its title.
Size topBarLimit(BuildContext context) =>
    Size.fromHeight(MediaQuery.sizeOf(context).height / 2);

/// The frame of a pushed screen: the page canvas, a floating top bar
/// with a glass back button, and an optional dock for the primary action.
///
/// Use a [PageScroll] as [body], or inside it. The page reports the extents of
/// its bars as [MediaQuery] padding, which [PageScroll] and [pagePadding] read.
class AppPage extends StatefulWidget {
  final String title;

  /// True for a page whose content starts with a [PageTitle]. The bar shows
  /// [title] only after that one scrolled away, so the page has one title.
  final bool hasPageTitle;
  final Widget body;
  final List<Widget> actions;

  /// The primary action, pinned above the home indicator on a solid ground.
  ///
  /// It moves up with the keyboard. With large text and the keyboard, the pinned
  /// parts would leave no room for the field. The button then moves to the end of
  /// the [PageScroll] in [body], and the title makes way until the keyboard
  /// closes.
  ///
  /// It ignores touches while a page above is leaving and shortly after, because
  /// both pages can have a button in this place (see [SettleTouches]).
  final Widget? dock;

  /// Replaces the default pop. Null pops the current route.
  final VoidCallback? onBack;

  /// False keeps the keyboard from resizing the body. The default lets
  /// focused fields stay visible.
  final bool resizeToAvoidBottomInset;

  const AppPage({
    super.key,
    required this.title,
    required this.body,
    this.hasPageTitle = false,
    this.actions = const [],
    this.dock,
    this.onBack,
    this.resizeToAvoidBottomInset = true,
  });

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  /// Height above the keyboard below which large text leaves too little room. The
  /// status bar, the round buttons, the title, and the dock take about 300 of it.
  static const double _roomForPinnedParts = 520;

  /// Keeps the state of the docked button while it changes its place.
  final GlobalKey _dockKey = GlobalKey();

  final ValueNotifier<bool> _pageTitleIsAway = ValueNotifier(false);

  @override
  void dispose() {
    _pageTitleIsAway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // The dock rides on top of the keyboard, so the primary action stays
    // reachable while a field has focus.
    final keyboard = widget.resizeToAvoidBottomInset
        ? media.viewInsets.bottom
        : 0.0;
    final keyboardOpen = keyboard > 0;
    final cramped =
        keyboardOpen &&
        usesLargeText(context) &&
        media.size.height - keyboard < _roomForPinnedParts;
    final dock = widget.dock == null
        ? null
        : SettleTouches.afterReturn(key: _dockKey, child: widget.dock!);

    // The canvas sits behind the whole Scaffold, so its glow runs under
    // the title with no seam.
    return AmbientCanvas(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // Content passes under the dock, so the fade of the dock lies over it.
        // PageScroll keeps a focused field above the dock and the keyboard.
        extendBody: true,
        resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
        appBar: PreferredSize(
          preferredSize: topBarLimit(context),
          child: AppTopBar(
            title: cramped ? '' : widget.title,
            showsTitle: widget.hasPageTitle ? _pageTitleIsAway : null,
            leading: GlassIconButton(
              icon: AppIcons.back,
              tooltip: 'Back',
              onPressed:
                  widget.onBack ?? () => Navigator.of(context).maybePop(),
            ),
            actions: [
              ...widget.actions,
              // The return key of a field with several lines starts a new line,
              // so the keyboard needs another way to close.
              if (media.viewInsets.bottom > 0)
                GlassIconButton(
                  icon: AppIcons.hideKeyboard,
                  tooltip: 'Close keyboard',
                  onPressed: () =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                ),
            ],
          ),
        ),
        bottomNavigationBar: dock == null || cramped
            ? null
            : Padding(
                padding: EdgeInsets.only(
                  // The fade counts as part of the dock, so revealed content
                  // rests above it.
                  top: DockGround.fadeExtent,
                  bottom: keyboard,
                ),
                child: MediaQuery(
                  // Above the keyboard there is no home indicator to clear.
                  data: keyboardOpen
                      ? media.copyWith(
                          viewPadding: media.viewPadding.copyWith(bottom: 0),
                        )
                      : media,
                  child: FocusTraversalGroup(child: ActionDock(child: dock)),
                ),
              ),
        // The dock lies beside the last rows on screen. Each part is a group, so
        // the Tab key goes through the whole page before it reaches the dock.
        body: FocusTraversalGroup(
          child: DockAtEnd(
            dock: cramped ? dock : null,
            child: PageTitleScope(
              isAway: _pageTitleIsAway,
              child: BelowTopBar(child: widget.body),
            ),
          ),
        ),
      ),
    );
  }
}

/// A group of rows on one solid surface, in the manner of an iOS inset
/// grouped list. Use it for settings, links, and any list of like items.
/// Rows are 64 pixels high or more.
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (header != null) ...[
          SectionHeading(title: header!),
          const SizedBox(height: AppSpace.heading),
        ],
        DecoratedBox(
          decoration: surfaceDecoration(context),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: Material(
              color: Colors.transparent,
              child: Column(
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: AppSpace.card,
                        endIndent: AppSpace.card,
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
            padding: const EdgeInsets.only(top: AppSpace.s2),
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
    final showChevron =
        (chevron ?? (onTap != null && trailing == null)) &&
        rowsShowChevron(context);
    // Above 2x text the leading icon gives its width to the title. The
    // icon only decorates; the title carries the meaning.
    final showIcon =
        icon != null && MediaQuery.textScalerOf(context).scale(10) <= 20;
    final valueText = value == null
        ? null
        : Text(
            value!,
            style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          );

    // With large text the switch or the chevron stands beside the title only, so
    // the words below have the whole width.
    final widensSubtitle = subtitle != null && usesLargeText(context);
    final details = subtitle == null
        ? null
        : WholeWordText(
            subtitle!,
            style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          );
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        WholeWordText(
          title,
          style: textTheme.bodyLarge?.copyWith(
            color: titleColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (details != null && !widensSubtitle) ...[
          const SizedBox(height: AppSpace.s1),
          details,
        ],
      ],
    );
    final row = Row(
      children: [
        if (showIcon) ...[
          Icon(
            icon,
            size: scaledIconSize(context, 24),
            color: destructive
                ? colors.error
                : iconColor ?? colors.textSecondary,
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: valueText == null
              ? texts
              // A long value moves below the title.
              : AdaptiveRow(
                  stackedGap: AppSpace.s1,
                  trailing: valueText,
                  child: texts,
                ),
        ),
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
    );
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpace.row),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.card,
          vertical: 14,
        ),
        child: widensSubtitle
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  row,
                  const SizedBox(height: AppSpace.s1),
                  details!,
                ],
              )
            : row,
      ),
    );

    if (onTap == null) {
      // Rows that only show text would otherwise be read as one block.
      return trailing == null
          ? MergeSemantics(child: content)
          : Semantics(container: true, child: content);
    }
    final button = InkWell(onTap: onTap, child: content);
    // A caller that hides the chevron gives the row another role, such as a
    // switch.
    return Semantics(
      container: true,
      button: chevron == false ? null : true,
      child: button,
    );
  }
}
