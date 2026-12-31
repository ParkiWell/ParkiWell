import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'accessibility_scope.dart';
import 'adaptive_layout.dart';
import 'liquid_glass.dart';
import 'liquid_lens.dart';

/// One destination of a [LiquidTabBar].
@immutable
class LiquidTab {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const LiquidTab({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}

/// A floating glass tab bar that refracts the content scrolling behind it.
///
/// A bead of glass rests under the selected tab. It lifts off the bar under
/// a finger, enlarges the icons it passes, and springs to the chosen tab on
/// release.
///
/// A tap opens the tab that the finger first touches. Movement during the tap,
/// such as a tremor, does not change it until the finger has clearly slid. A
/// slide is optional: it moves the bead to another tab before release.
///
/// Five labels share the width, so at large text sizes the tabs take widths
/// that suit their labels. Text beyond that size appears in full above the bar
/// while a finger rests on a tab, as it does over the tab bar of iOS.
class LiquidTabBar extends StatefulWidget {
  final List<LiquidTab> tabs;
  final int currentIndex;

  /// Also called for a tap on the current tab.
  final ValueChanged<int> onSelected;

  /// Keys for the tab items, used as targets by the guided tour.
  final List<GlobalKey>? itemKeys;

  /// Height of the bar. It grows with the text size, because its labels do.
  static double heightOf(BuildContext context) =>
      72 + 26 * (_growthOf(context) - 1) / (_maxGrowth - 1);

  /// The labels and the icons grow up to this factor. The name over the bar and
  /// the page title carry the full text size.
  static const double _maxGrowth = 1.5;
  static double _growthOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1).clamp(1.0, _maxGrowth);

  /// Widest the bar grows, so each tab stays a short reach from the next on
  /// an iPad.
  static const double maxWidth = 560;

  const LiquidTabBar({
    super.key,
    required this.tabs,
    required this.currentIndex,
    required this.onSelected,
    this.itemKeys,
  });

  @override
  State<LiquidTabBar> createState() => _LiquidTabBarState();
}

class _LiquidTabBarState extends State<LiquidTabBar>
    with TickerProviderStateMixin {
  static const double _inset = 5;

  /// Distance a finger moves along the bar before a tap becomes a slide.
  static const double _slideStart = 40;

  /// Distance past the edge of a tab at which a slide leaves that tab.
  static const double _slideHold = 10;

  late _TabMetrics _metrics;

  /// How far a finger may stray above or below the bar and still select.
  static const double _strayDistance = 48;

  static final _travel = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 340,
    ratio: 0.78,
  );
  static final _follow = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 900,
    ratio: 0.95,
  );

  /// Droplet position in tab units: 0 is centred on the first tab.
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: widget.currentIndex.toDouble(),
  );
  late final AnimationController _lift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 170),
    reverseDuration: const Duration(milliseconds: 420),
  );
  late final Listenable _motion = Listenable.merge([_position, _lift]);

  int? _pointer;
  double _downX = 0;
  bool _sliding = false;

  /// The tab under a finger that is still down.
  final ValueNotifier<int?> _held = ValueNotifier(null);
  double get _height => LiquidTabBar.heightOf(context);
  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void didUpdateWidget(LiquidTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex && _pointer == null) {
      _settle(widget.currentIndex);
    }
  }

  @override
  void dispose() {
    _position.dispose();
    _lift.dispose();
    _held.dispose();
    super.dispose();
  }

  void _springTo(double target, SpringDescription spring) {
    _position.animateWith(
      SpringSimulation(spring, _position.value, target, _position.velocity),
    );
  }

  void _settle(int index) {
    if (_still) {
      _position.value = index.toDouble();
      _lift.value = 0;
      return;
    }
    _springTo(index.toDouble(), _travel);
    _lift.reverse();
  }

  void _onDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _downX = event.localPosition.dx;
    _sliding = false;
    _held.value = _metrics.tabAt(_downX);
    HapticUtils.lightImpact();
    if (_still) {
      _position.value = _held.value!.toDouble();
      return;
    }
    _lift.forward();
    _springTo(_held.value!.toDouble(), _travel);
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final x = event.localPosition.dx;
    if (!_sliding) {
      if ((x - _downX).abs() < _slideStart) return;
      _sliding = true;
    }
    final held = _held.value!;
    final next = _metrics.tabAt(x);
    if (next != held && _metrics.distanceFrom(held, x) > _slideHold) {
      _held.value = next;
      HapticUtils.selectionClick();
      if (_still) _position.value = next.toDouble();
    }
    if (_still) return;
    // The droplet leans toward the finger, so it reads as held by the nearest
    // tab while it follows the hand.
    final target = _held.value!;
    final lean = (_metrics.unitsAt(x) - target).clamp(-0.6, 0.6);
    _springTo(target + lean * 0.55, _follow);
  }

  void _onUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    final held = _held.value;
    _pointer = null;
    _held.value = null;
    final dy = event.localPosition.dy;
    final inside = dy > -_strayDistance && dy < _height + _strayDistance;
    if (held == null || !inside) {
      _settle(widget.currentIndex);
      return;
    }
    _settle(held);
    _select(held);
  }

  void _onCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _held.value = null;
    _settle(widget.currentIndex);
  }

  void _select(int index) {
    if (index != widget.currentIndex) HapticUtils.selectionClick();
    widget.onSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final lens = LiquidLens.isSupported && !usesSolidSurfaces(context);

    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: LiquidTabBar.maxWidth),
        child: SizedBox(
          height: _height,
          child: LayoutBuilder(
            builder: (context, box) {
              _metrics = _TabMetrics.of(context, widget.tabs, box.maxWidth);
              final bar = Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _onDown,
                onPointerMove: _onMove,
                onPointerUp: _onUp,
                onPointerCancel: _onCancel,
                child: _bar(isDark, lens),
              );
              if (!_metrics.needsLargeName) return bar;
              return Stack(
                clipBehavior: Clip.none,
                fit: StackFit.expand,
                children: [bar, _largeName(box.maxWidth)],
              );
            },
          ),
        ),
      ),
    );
  }

  /// The icon and the name of the held tab at the full text size. It has one
  /// place above the middle of the bar, clear of the finger.
  Widget _largeName(double width) => Positioned(
    left: 0,
    right: 0,
    bottom: _height + AppSpace.s3,
    child: IgnorePointer(
      child: ExcludeSemantics(
        child: ValueListenableBuilder<int?>(
          valueListenable: _held,
          builder: (context, held, _) => held == null
              ? const SizedBox.shrink()
              : Center(
                  heightFactor: 1,
                  child: _LargeTabName(tab: widget.tabs[held], width: width),
                ),
        ),
      ),
    ),
  );

  Widget _bar(bool isDark, bool lens) {
    final colors = context.colors;
    final radius = BorderRadius.circular(_height / 2);
    final items = Padding(
      padding: const EdgeInsets.symmetric(horizontal: _inset),
      child: Row(
        children: [
          for (var i = 0; i < widget.tabs.length; i++)
            SizedBox(width: _metrics.widths[i], child: _item(i, colors)),
        ],
      ),
    );

    if (lens) {
      return GlassShadow(
        borderRadius: radius,
        child: LiquidLens(
          radius: _height / 2,
          style: LensStyle.bar(dark: isDark),
          drop: () => _drop(colors, isDark),
          dropMotion: _motion,
          child: items,
        ),
      );
    }
    return Glass(
      live: true,
      borderRadius: radius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _position,
            builder: (context, _) =>
                Stack(children: [_restingPill(colors, isDark)]),
          ),
          items,
        ],
      ),
    );
  }

  /// The tinted pill under the selected tab, for renderers without the lens.
  Widget _restingPill(AppColors colors, bool isDark) => Positioned(
    left:
        _metrics.centerAt(_position.value) -
        _metrics.widthAt(_position.value) / 2,
    top: _inset,
    bottom: _inset,
    width: _metrics.widthAt(_position.value),
    child: DecoratedBox(
      decoration: ShapeDecoration(
        color: (isDark ? Colors.white : colors.primary).withValues(
          alpha: isDark ? 0.2 : 0.15,
        ),
        shape: const StadiumBorder(),
      ),
    ),
  );

  LensDrop _drop(AppColors colors, bool isDark) {
    final itemWidth = _metrics.widthAt(_position.value);
    final lift = Curves.easeOut.transform(_lift.value);
    // Speed stretches the droplet along the bar and thins it, so its volume
    // looks constant.
    final stretch = math.min(_position.velocity.abs() * 0.018, 0.26);
    final width = itemWidth * (1 + 0.24 * lift + stretch);
    final height = (_height - _inset * 2) * (1 + 0.26 * lift - stretch * 0.4);
    return LensDrop(
      rect: Rect.fromCenter(
        center: Offset(_metrics.centerAt(_position.value), _height / 2),
        width: width,
        height: height,
      ),
      lift: lift,
      tint: (isDark ? const Color(0xFF9CC0FF) : colors.primary).withValues(
        alpha: (isDark ? 0.26 : 0.17) * (1 - 0.7 * lift),
      ),
    );
  }

  Widget _item(int index, AppColors colors) {
    final tab = widget.tabs[index];
    final selected = index == widget.currentIndex;

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: tab.label,
      onTap: () => _select(index),
      child: ExcludeSemantics(
        child: FocusableActionDetector(
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _select(index);
                return null;
              },
            ),
          },
          child: Builder(
            builder: (context) {
              final focused =
                  Focus.of(context).hasFocus &&
                  FocusManager.instance.highlightMode ==
                      FocusHighlightMode.traditional;
              return Container(
                key: widget.itemKeys?[index],
                margin: const EdgeInsets.symmetric(vertical: _inset),
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  shape: StadiumBorder(
                    side: focused
                        ? BorderSide(
                            color: colors.textPrimary,
                            width: AppEdge.focus,
                          )
                        : BorderSide.none,
                  ),
                ),
                child: AnimatedBuilder(
                  animation: _motion,
                  builder: (context, _) => _itemFace(tab, index, colors),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Color and size follow the droplet, so each icon lights up and grows as
  /// the droplet passes over it.
  Widget _itemFace(LiquidTab tab, int index, AppColors colors) {
    final nearness = (1 - (_position.value - index).abs()).clamp(0.0, 1.0);
    final color = Color.lerp(
      colors.navUnselected,
      colors.navSelected,
      nearness,
    );
    final active = nearness > 0.5;
    final lift = 1 + 0.14 * nearness * _lift.value;
    final icon = Icon(
      active ? tab.activeIcon : tab.icon,
      color: color,
      size: 25 * LiquidTabBar._growthOf(context),
    );
    // Labels that fill their tabs stay as they are, because a larger one would
    // run into its neighbor.
    return Transform.scale(
      scale: _metrics.isCrowded ? 1 : lift,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _metrics.isCrowded ? Transform.scale(scale: lift, child: icon) : icon,
          const SizedBox(height: 3),
          Text(
            tab.label,
            maxLines: 1,
            softWrap: false,
            textScaler: TextScaler.linear(_metrics.labelScale),
            style: _tabLabelStyle(active: active).copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

TextStyle _tabLabelStyle({required bool active}) => TextStyle(
  fontSize: 13,
  height: 1.2,
  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
);

/// Where the tabs of a [LiquidTabBar] sit at one width and text size.
class _TabMetrics {
  final List<double> widths;

  /// Growth of the labels. All of them use it, so they keep one size.
  final double labelScale;

  /// True when the person reads larger text than the labels can show.
  final bool needsLargeName;

  /// True when each tab is only as wide as its label needs.
  final bool isCrowded;

  final List<double> _lefts;

  _TabMetrics._(
    this.widths,
    this.labelScale,
    this.needsLargeName, {
    this.isCrowded = false,
  }) : _lefts = [
         for (var i = 0; i < widths.length; i++)
           _LiquidTabBarState._inset +
               widths.take(i).fold(0.0, (sum, width) => sum + width),
       ];

  /// Space beside a label, so that two neighbors do not read as one word.
  static const double _labelGap = 8;

  /// The same space when all tabs have one width. Only the longest label is
  /// this close to its neighbors.
  static const double _equalGap = 6;

  /// Tabs keep one width while their labels lose less than a point by it.
  static const double _equalTolerance = 0.92;

  /// Extra width of the first and the last tab, whose labels would otherwise
  /// touch the round ends of the bar.
  static const double _endRoom = 10;

  /// Narrowest tab, so that each one is a full target.
  static const double _smallestTab = 48;

  factory _TabMetrics.of(
    BuildContext context,
    List<LiquidTab> tabs,
    double barWidth,
  ) {
    final base = DefaultTextStyle.of(
      context,
    ).style.merge(_tabLabelStyle(active: true));
    final labels = [for (final tab in tabs) _measure(tab.label, base)];
    final available = barWidth - _LiquidTabBarState._inset * 2;
    final equal = available / tabs.length;
    final longest = labels.reduce(math.max);
    final growth = LiquidTabBar._growthOf(context);
    final wanted = MediaQuery.textScalerOf(context).scale(13) / 13;

    // A person who reads the default size needs no larger name.
    bool isTooSmall(double scale) => wanted > math.max(scale, 1) * 1.05;

    final equalScale = math.min(growth, (equal - _equalGap) / longest);
    if (equalScale >= growth * _equalTolerance) {
      return _TabMetrics._(
        List.filled(tabs.length, equal),
        equalScale,
        isTooSmall(equalScale),
      );
    }
    // Equal shares would hold every label to the size of the longest one. A
    // tab as wide as its own label leaves more room for all of them.
    List<double> widthsAt(double scale) => [
      for (final (i, width) in labels.indexed)
        math.max(
          _smallestTab,
          width * scale +
              _labelGap +
              (i == 0 || i == tabs.length - 1 ? _endRoom : 0),
        ),
    ];
    double totalOf(List<double> widths) =>
        widths.fold(0, (sum, width) => sum + width);
    var scale = growth;
    while (scale > 0.5 && totalOf(widthsAt(scale)) > available) {
      scale -= 0.01;
    }
    final widths = widthsAt(scale);
    final spare = (available - totalOf(widths)) / tabs.length;
    return _TabMetrics._(
      [for (final width in widths) width + spare],
      scale,
      isTooSmall(scale),
      isCrowded: true,
    );
  }

  static double _measure(String label, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  double _center(int index) => _lefts[index] + widths[index] / 2;

  int tabAt(double x) {
    for (var i = 0; i < widths.length; i++) {
      if (x < _lefts[i] + widths[i]) return i;
    }
    return widths.length - 1;
  }

  /// How far [x] is outside tab [index]. Zero is inside it.
  double distanceFrom(int index, double x) => math.max(
    0,
    math.max(_lefts[index] - x, x - _lefts[index] - widths[index]),
  );

  /// [x] in tab units, where a whole number is the center of a tab.
  double unitsAt(double x) {
    if (x <= _center(0)) return 0;
    for (var i = 1; i < widths.length; i++) {
      if (x <= _center(i)) {
        return i - 1 + (x - _center(i - 1)) / (_center(i) - _center(i - 1));
      }
    }
    return widths.length - 1;
  }

  double centerAt(double units) => _between(units, _center);

  double widthAt(double units) => _between(units, (i) => widths[i]);

  /// Reads [value] between two tabs. The spring may pass the first or the last
  /// tab a little, so the line continues there.
  double _between(double units, double Function(int index) value) {
    if (widths.length < 2) return value(0);
    final from = units.floor().clamp(0, widths.length - 2);
    final start = value(from);
    return start + (value(from + 1) - start) * (units - from);
  }
}

/// The name of a tab at the full text size, for a person who cannot read the
/// labels of the bar.
class _LargeTabName extends StatelessWidget {
  final LiquidTab tab;
  final double width;

  const _LargeTabName({required this.tab, required this.width});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = Theme.of(context).textTheme.titleLarge;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.border),
        boxShadow: surfaceShadow(context),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.card,
          vertical: AppSpace.s4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(tab.activeIcon, size: 56, color: colors.navSelected),
            const SizedBox(height: AppSpace.s2),
            Text(
              tab.label,
              textScaler: wholeWordScaler(
                context,
                texts: [tab.label],
                style: style,
                width: width - AppSpace.card * 2,
              ),
              style: style,
            ),
          ],
        ),
      ),
    );
  }
}
