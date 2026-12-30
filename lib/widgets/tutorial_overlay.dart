import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/tutorial_service.dart';
import '../theme/app_theme.dart';
import 'tutorial_tooltip.dart';

/// Hosts the guided tour above [child].
///
/// The overlay dims the screen, cuts a spotlight around the current step's
/// target, and shows a card that explains it. Every target must be a
/// descendant of [child]: the overlay cannot cover a route pushed on top of
/// the screen that owns it, so tour steps stay on that screen.
///
/// A target must also be built when its step starts. A lazy list does not
/// build children that are far off screen, so a target there has to sit
/// near the top of the list.
///
/// An overlay with no [steps] never starts or paints the tour. Screens that
/// wrap themselves without steps are inert.
class TutorialOverlay extends StatefulWidget {
  final Widget child;
  final List<TutorialStep> steps;

  /// Runs when the tour is over.
  final VoidCallback? onEnd;
  final bool enabled;

  const TutorialOverlay({
    super.key,
    required this.child,
    required this.steps,
    this.onEnd,
    this.enabled = true,
  });

  @override
  State<TutorialOverlay> createState() => _TutorialOverlayState();
}

class _TutorialOverlayState extends State<TutorialOverlay> {
  /// A tap on Next within this time of the card appearing is ignored, so
  /// an accidental second tap does not skip a step.
  static const Duration _advanceGuard = Duration(milliseconds: 350);

  final TutorialService _service = TutorialService();
  final GlobalKey _overlayStackKey = GlobalKey();

  Rect? _targetRect;

  /// Index of the step whose target lookup has finished. The card shows
  /// only when this equals the current step.
  int _resolvedStepIndex = -1;
  int _lastStepIndex = -1;

  /// True for [_advanceGuard] after a card appears.
  bool _guardActive = false;
  Timer? _guardTimer;

  bool get _ownsTour => widget.enabled && widget.steps.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _service.addListener(_onTutorialChanged);
    _startIfNeeded();
  }

  @override
  void didUpdateWidget(covariant TutorialOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.steps != widget.steps) {
      _startIfNeeded();
    }
  }

  @override
  void dispose() {
    _guardTimer?.cancel();
    _service.removeListener(_onTutorialChanged);
    super.dispose();
  }

  Future<void> _startIfNeeded() async {
    if (!_ownsTour || _service.isActive) return;

    final shouldShow = await _service.shouldShowTutorial();
    if (!mounted || !shouldShow || _service.isActive) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _service.isActive) return;
      _service.start(widget.steps, onEnd: widget.onEnd);
    });
    // A post-frame callback does not request a frame by itself.
    WidgetsBinding.instance.scheduleFrame();
  }

  void _onTutorialChanged() {
    if (!mounted || !_ownsTour) return;
    if (_service.restartRequested && !_service.isActive) {
      _service.consumeRestartRequest();
      _startIfNeeded();
    }
    final index = _service.currentStepIndex;
    if (index != _lastStepIndex) {
      _lastStepIndex = index;
      setState(() {});
      if (_service.isActive) unawaited(_resolveTarget(index));
    }
  }

  /// Finds the current step's target and records its rectangle. A step with
  /// no target resolves at once. A missing target ends in a centered card,
  /// or in the next step when the step is optional.
  Future<void> _resolveTarget(int stepIndex) async {
    final step = _service.currentStep;
    if (step == null) return;

    bool stale() => !mounted || _service.currentStepIndex != stepIndex;

    void resolve(Rect? rect) {
      _guardTimer?.cancel();
      _guardTimer = Timer(_advanceGuard, () => _guardActive = false);
      setState(() {
        _targetRect = rect;
        _resolvedStepIndex = stepIndex;
        _guardActive = true;
      });
    }

    final key = step.targetKey;
    if (key == null) {
      resolve(null);
      return;
    }

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    var ensuredVisible = false;
    // The target's tab can still be mounting, so the lookup retries for
    // about 1.5 seconds before it gives up.
    for (var attempt = 0; attempt < 10; attempt++) {
      await Future<void>.delayed(
        Duration(milliseconds: attempt == 0 ? 80 : 150),
      );
      if (stale()) return;
      final targetContext = key.currentContext;
      if (targetContext == null) continue;

      if (!ensuredVisible) {
        ensuredVisible = true;
        if (!targetContext.mounted) continue;
        // A target already in clear view stays where it is, so the tour
        // leaves each screen scrolled as the user left it.
        final before = _rectOf(key, step);
        if (before == null ||
            !_inClearView(before, targetContext) ||
            !_hasRoomForCard(before)) {
          try {
            await Scrollable.ensureVisible(
              targetContext,
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              // Near the top, which leaves the most room below the target
              // for the card.
              alignment: 0.04,
            );
          } catch (_) {
            // The target is not inside a scrollable.
          }
        }
        if (stale()) return;
      }

      final rect = _rectOf(key, step);
      if (rect != null) {
        resolve(rect);
        // The tab transition can still be moving the target. Measure once
        // more after it settles.
        await Future<void>.delayed(const Duration(milliseconds: 360));
        if (stale()) return;
        _remeasure();
        return;
      }
    }

    if (stale()) return;
    if (step.optional) {
      await _service.next();
      return;
    }
    resolve(null);
  }

  /// True when [rect] sits between the floating top bar and the floating
  /// bottom bar, where the user can see all of it.
  ///
  /// Both bars grow with the text size. The scroll view that holds the target
  /// starts below the top bar and reports the rest as padding, so its measures
  /// replace the default ones where they leave less room.
  bool _inClearView(Rect rect, BuildContext target) {
    final media = MediaQuery.of(context);
    var top = media.viewPadding.top + 72;
    var bottom = media.size.height - media.viewPadding.bottom - 104;
    final viewport =
        Scrollable.maybeOf(target)?.context.findRenderObject() as RenderBox?;
    final overlay =
        _overlayStackKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewport != null && viewport.hasSize && overlay != null) {
      final bounds = MatrixUtils.transformRect(
        viewport.getTransformTo(overlay),
        Offset.zero & viewport.size,
      );
      final inset = MediaQuery.paddingOf(target);
      top = math.max(top, bounds.top + inset.top);
      bottom = math.min(bottom, bounds.bottom - inset.bottom);
    }
    return rect.top >= top && rect.bottom <= bottom;
  }

  /// Room in which a card shows all its text at the current text size.
  /// About 300 points hold a step at the default size. It grows with text
  /// up to 2x, past which every card scrolls.
  static double _comfortableRoom(MediaQueryData media) =>
      _CardLayout._comfortableAtDefault *
      media.textScaler.scale(1).clamp(1.0, 2.0);

  /// True when one side of [rect] has room for the whole card.
  bool _hasRoomForCard(Rect rect) {
    final media = MediaQuery.of(context);
    final needed = _comfortableRoom(media);
    final above = rect.top - 14 - media.viewPadding.top - 16;
    final below =
        media.size.height - media.viewPadding.bottom - 16 - rect.bottom - 14;
    return math.max(above, below) >= needed;
  }

  void _remeasure() {
    if (!mounted || !_service.isActive) return;
    if (_resolvedStepIndex != _service.currentStepIndex) return;
    final step = _service.currentStep;
    final key = step?.targetKey;
    if (step == null || key == null) return;
    final rect = _rectOf(key, step);
    if (rect == null || _targetRect == null) return;
    final moved =
        (rect.left - _targetRect!.left).abs() > 0.5 ||
        (rect.top - _targetRect!.top).abs() > 0.5 ||
        (rect.width - _targetRect!.width).abs() > 0.5 ||
        (rect.height - _targetRect!.height).abs() > 0.5;
    if (moved) setState(() => _targetRect = rect);
  }

  Rect? _rectOf(GlobalKey key, TutorialStep step) {
    final renderBox = key.currentContext?.findRenderObject() as RenderBox?;
    final overlayBox =
        _overlayStackKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null ||
        overlayBox == null ||
        !renderBox.hasSize ||
        !overlayBox.hasSize ||
        !renderBox.attached ||
        !overlayBox.attached) {
      return null;
    }
    // A feature that is off builds an empty box under its key. It counts
    // as missing, so an optional step for it is skipped.
    if (renderBox.size.isEmpty) return null;

    final rect = MatrixUtils.transformRect(
      renderBox.getTransformTo(overlayBox),
      Offset.zero & renderBox.size,
    );
    final padded = step.spotlightPadding.inflateRect(rect);
    // Keeps the ring inside the screen for targets at an edge.
    final bounds = (Offset.zero & overlayBox.size).deflate(6);
    final clamped = padded.intersect(bounds);
    if (clamped.width <= 1 || clamped.height <= 1) return null;
    return clamped;
  }

  void _next() {
    if (_guardActive) return;
    unawaited(_service.next());
  }

  @override
  Widget build(BuildContext context) {
    final step = _service.currentStep;
    final active = _ownsTour && _service.isActive && step != null;
    if (active && _resolvedStepIndex == _service.currentStepIndex) {
      // Layout can change under the tour (rotation, text size).
      WidgetsBinding.instance.addPostFrameCallback((_) => _remeasure());
    }
    return Stack(
      key: _overlayStackKey,
      children: [widget.child, if (active) _buildOverlay(context, step)],
    );
  }

  Widget _buildOverlay(BuildContext context, TutorialStep step) {
    final colors = context.colors;
    final media = MediaQuery.of(context);
    final reduceMotion = media.disableAnimations;
    final resolved = _resolvedStepIndex == _service.currentStepIndex;
    final rect = resolved ? _targetRect : null;
    final index = _service.currentStepIndex;
    final isLast = index == _service.totalSteps - 1;
    final scrim = context.isDarkMode
        ? Colors.black.withValues(alpha: 0.66)
        : colors.textPrimary.withValues(alpha: 0.5);

    return Positioned.fill(
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            // BlockSemantics hides the app behind the tour from screen
            // readers. The barrier absorbs taps and is excluded so readers
            // land on the card.
            Positioned.fill(
              child: BlockSemantics(
                child: GestureDetector(
                  onTap: () {},
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  // The spotlight glides from one target to the next. A
                  // step with no target paints the plain scrim.
                  child: rect == null
                      ? CustomPaint(
                          painter: _SpotlightPainter(hole: null, scrim: scrim),
                        )
                      : TweenAnimationBuilder<Rect?>(
                          tween: RectTween(begin: rect, end: rect),
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 300),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, _) => CustomPaint(
                            painter: _SpotlightPainter(
                              hole: value,
                              scrim: scrim,
                            ),
                          ),
                        ),
                ),
              ),
            ),
            if (resolved)
              Positioned.fill(
                child: CustomSingleChildLayout(
                  delegate: _CardLayout(
                    target: rect,
                    safeArea: media.viewPadding,
                    preferAbove:
                        step.tooltipPosition == TutorialTooltipPosition.above,
                    comfortableRoom: _comfortableRoom(media),
                  ),
                  child: AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.04),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    layoutBuilder: (currentChild, _) =>
                        currentChild ?? const SizedBox.shrink(),
                    child: KeyedSubtree(
                      key: ValueKey<int>(index),
                      child: TutorialTooltip(
                        title: step.title,
                        description: step.description,
                        actionLabel:
                            step.actionLabel ?? (isLast ? 'Done' : 'Next'),
                        currentStep: index + 1,
                        totalSteps: _service.totalSteps,
                        onNext: _next,
                        onSkip: () => unawaited(_service.skip()),
                        onBack: _service.canGoBack ? _service.previous : null,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Places the card on the side of the spotlight with room for it, inside
/// the safe area, and centres it when the step has no target.
///
/// The card's height is limited to the room on the chosen side, so the
/// card never covers the target it describes. Its text scrolls when the
/// room is short. Only when neither side has [_minRoom] does the card
/// overlap the target.
class _CardLayout extends SingleChildLayoutDelegate {
  final Rect? target;
  final EdgeInsets safeArea;
  final bool preferAbove;

  /// Room in which the card shows all its text without scrolling.
  final double comfortableRoom;

  static const double _margin = 16;
  static const double _gap = 14;

  /// Smallest room in which the card still shows its title, some text,
  /// and its buttons.
  static const double _minRoom = 220;

  /// Room a card needs at the default text size.
  static const double _comfortableAtDefault = 300;

  const _CardLayout({
    required this.target,
    required this.safeArea,
    required this.preferAbove,
    required this.comfortableRoom,
  });

  double _roomAbove(Rect rect) => rect.top - _gap - safeArea.top - _margin;

  double _roomBelow(Size size, Rect rect) =>
      size.height - safeArea.bottom - _margin - rect.bottom - _gap;

  /// True when the card goes above the target.
  bool _placeAbove(Size size, Rect rect) {
    final above = _roomAbove(rect);
    final below = _roomBelow(size, rect);
    final preferred = preferAbove ? above : below;
    final other = preferAbove ? below : above;
    // The preferred side wins when the card fits there whole, then the
    // other side, then whichever side is larger.
    if (preferred >= comfortableRoom) return preferAbove;
    if (other >= comfortableRoom) return !preferAbove;
    if (preferred >= _minRoom && preferred >= other) return preferAbove;
    return above > below;
  }

  @override
  Size getSize(BoxConstraints constraints) => constraints.biggest;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final maxWidth = (size.width - _margin * 2).clamp(0.0, 440.0);
    final fullHeight = (size.height - safeArea.vertical - _margin * 2).clamp(
      0.0,
      double.infinity,
    );
    final rect = target;
    if (rect == null) {
      return BoxConstraints(maxWidth: maxWidth, maxHeight: fullHeight);
    }
    final room = _placeAbove(size, rect)
        ? _roomAbove(rect)
        : _roomBelow(size, rect);
    // At large text sizes a side that lacks room for the whole card leaves
    // only a line or two of body visible, so the card takes the full
    // height instead and may cover the target.
    final largeText = comfortableRoom >= 2 * _comfortableAtDefault;
    final cramped = room < _minRoom || (largeText && room < comfortableRoom);
    return BoxConstraints(
      maxWidth: maxWidth,
      maxHeight: cramped ? fullHeight : room,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = (size.width - childSize.width) / 2;
    final minY = safeArea.top + _margin;
    final maxY = math.max(
      minY,
      size.height - safeArea.bottom - _margin - childSize.height,
    );
    final rect = target;
    if (rect == null) {
      return Offset(
        x,
        ((size.height - childSize.height) / 2).clamp(minY, maxY),
      );
    }
    final y = _placeAbove(size, rect)
        ? rect.top - _gap - childSize.height
        : rect.bottom + _gap;
    return Offset(x, y.clamp(minY, maxY));
  }

  @override
  bool shouldRelayout(covariant _CardLayout oldDelegate) =>
      oldDelegate.target != target ||
      oldDelegate.safeArea != safeArea ||
      oldDelegate.preferAbove != preferAbove ||
      oldDelegate.comfortableRoom != comfortableRoom;
}

class _SpotlightPainter extends CustomPainter {
  final Rect? hole;
  final Color scrim;

  const _SpotlightPainter({required this.hole, required this.scrim});

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final rect = hole;
    if (rect == null || rect.width <= 1 || rect.height <= 1) {
      canvas.drawRect(full, Paint()..color = scrim);
      return;
    }

    final radius = Radius.circular(
      (rect.shortestSide / 2).clamp(12.0, AppRadius.card),
    );
    final spotlight = RRect.fromRectAndRadius(rect, radius);
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(full),
        Path()..addRRect(spotlight),
      ),
      Paint()..color = scrim,
    );
    canvas.drawRRect(
      spotlight,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.95)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) =>
      oldDelegate.hole != hole || oldDelegate.scrim != scrim;
}
