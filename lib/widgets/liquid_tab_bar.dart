import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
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
/// release. A finger may land anywhere on the bar and slide: the tab under
/// it at release is the one that opens, so a tremor on the way down does
/// not open the wrong tab.
class LiquidTabBar extends StatefulWidget {
  final List<LiquidTab> tabs;
  final int currentIndex;
  final ValueChanged<int> onSelected;

  /// Keys for the tab items, used as targets by the guided tour.
  final List<GlobalKey>? itemKeys;

  /// Height of the bar. It grows with the text size, because its labels do.
  static double heightOf(BuildContext context) =>
      72 + 26 * (_growthOf(context) - 1) / (_maxGrowth - 1);

  /// Five labels share the width of the bar, so they and the icons grow up to
  /// this factor. A screen reader and the large title carry the name beyond it.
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

  double _labelScale = 1;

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
  int? _hovered;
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

  double _tabUnits(double x, double width) {
    final itemWidth = (width - _inset * 2) / widget.tabs.length;
    return ((x - _inset) / itemWidth - 0.5).clamp(
      0.0,
      widget.tabs.length - 1.0,
    );
  }

  void _onDown(PointerDownEvent event, double width) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    final units = _tabUnits(event.localPosition.dx, width);
    _hovered = units.round();
    if (_still) return;
    HapticUtils.lightImpact();
    _lift.forward();
    _springTo(_hovered!.toDouble(), _travel);
  }

  void _onMove(PointerMoveEvent event, double width) {
    if (event.pointer != _pointer) return;
    final units = _tabUnits(event.localPosition.dx, width);
    final hovered = units.round();
    if (hovered != _hovered) {
      _hovered = hovered;
      HapticUtils.selectionClick();
    }
    if (_still) return;
    // The droplet leans toward the tab under the finger, so it reads as
    // held by the nearest tab while it follows the hand.
    _springTo(hovered + (units - hovered) * 0.55, _follow);
  }

  void _onUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    final hovered = _hovered;
    _pointer = null;
    _hovered = null;
    final dy = event.localPosition.dy;
    final inside = dy > -_strayDistance && dy < _height + _strayDistance;
    if (hovered == null || !inside) {
      _settle(widget.currentIndex);
      return;
    }
    _settle(hovered);
    _select(hovered);
  }

  void _onCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _hovered = null;
    _settle(widget.currentIndex);
  }

  void _select(int index) {
    if (index == widget.currentIndex) return;
    HapticUtils.selectionClick();
    widget.onSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final lens = LiquidLens.isSupported && !MediaQuery.highContrastOf(context);

    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: LiquidTabBar.maxWidth),
        child: SizedBox(
          height: _height,
          child: LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              final itemWidth = (width - _inset * 2) / widget.tabs.length;
              _labelScale = _fittingLabelScale(context, itemWidth);
              return Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) => _onDown(event, width),
                onPointerMove: (event) => _onMove(event, width),
                onPointerUp: _onUp,
                onPointerCancel: _onCancel,
                child: _bar(isDark, itemWidth, lens),
              );
            },
          ),
        ),
      ),
    );
  }

  TextStyle _labelStyle({required bool active}) => TextStyle(
    fontSize: 13,
    height: 1.2,
    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
  );

  /// The text growth at which the longest label still fits its share of the
  /// bar. All labels use it, so they keep one size.
  double _fittingLabelScale(BuildContext context, double itemWidth) {
    final base = DefaultTextStyle.of(context).style;
    double longest = 0;
    for (final tab in widget.tabs) {
      final painter = TextPainter(
        text: TextSpan(
          text: tab.label,
          style: base.merge(_labelStyle(active: true)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      longest = math.max(longest, painter.width);
      painter.dispose();
    }
    return math.min(LiquidTabBar._growthOf(context), (itemWidth - 6) / longest);
  }

  Widget _bar(bool isDark, double itemWidth, bool lens) {
    final colors = context.colors;
    final radius = BorderRadius.circular(_height / 2);
    final items = Padding(
      padding: const EdgeInsets.symmetric(horizontal: _inset),
      child: Row(
        children: [
          for (var i = 0; i < widget.tabs.length; i++)
            Expanded(child: _item(i, colors)),
        ],
      ),
    );

    if (lens) {
      return GlassShadow(
        borderRadius: radius,
        child: LiquidLens(
          radius: _height / 2,
          style: LensStyle.bar(dark: isDark),
          drop: () => _drop(colors, isDark, itemWidth),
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
                Stack(children: [_restingPill(colors, isDark, itemWidth)]),
          ),
          items,
        ],
      ),
    );
  }

  /// The tinted pill under the selected tab, for renderers without the lens.
  Widget _restingPill(AppColors colors, bool isDark, double itemWidth) =>
      Positioned(
        left: _inset + itemWidth * _position.value,
        top: _inset,
        bottom: _inset,
        width: itemWidth,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: (isDark ? Colors.white : colors.primary).withValues(
              alpha: isDark ? 0.2 : 0.15,
            ),
            shape: const StadiumBorder(),
          ),
        ),
      );

  LensDrop _drop(AppColors colors, bool isDark, double itemWidth) {
    final lift = Curves.easeOut.transform(_lift.value);
    // Speed stretches the droplet along the bar and thins it, so its volume
    // looks constant.
    final stretch = math.min(_position.velocity.abs() * 0.018, 0.26);
    final width = itemWidth * (1 + 0.24 * lift + stretch);
    final height = (_height - _inset * 2) * (1 + 0.26 * lift - stretch * 0.4);
    return LensDrop(
      rect: Rect.fromCenter(
        center: Offset(
          _inset + itemWidth * (_position.value + 0.5),
          _height / 2,
        ),
        width: width,
        height: height,
      ),
      lift: lift,
      tint: (isDark ? const Color(0xFF9CC0FF) : colors.primary).withValues(
        alpha: (isDark ? 0.3 : 0.17) * (1 - 0.7 * lift),
      ),
    );
  }

  Widget _item(int index, AppColors colors) {
    final tab = widget.tabs[index];
    final selected = index == widget.currentIndex;

    return Semantics(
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
                        ? BorderSide(color: colors.primary, width: 3)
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
    return Transform.scale(
      scale: 1 + 0.14 * nearness * _lift.value,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            active ? tab.activeIcon : tab.icon,
            color: color,
            size: 25 * LiquidTabBar._growthOf(context),
          ),
          const SizedBox(height: 3),
          Text(
            tab.label,
            maxLines: 1,
            softWrap: false,
            textScaler: TextScaler.linear(_labelScale),
            style: _labelStyle(active: active).copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
