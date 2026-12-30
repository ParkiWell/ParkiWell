import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'liquid_glass.dart' show DockGround;

/// The frame of a bottom sheet: a grab handle, a title, scrolling content,
/// and an action that stays in view under it.
///
/// The content scrolls when large text or the keyboard makes the sheet
/// taller than the screen. With both at once the title and the action would
/// leave no room for the field being typed in. The sheet then keeps the height
/// it had without the keyboard and scrolls as a whole.
class SheetFrame extends StatelessWidget {
  final String title;
  final String? description;
  final Widget child;
  final Widget? action;

  const SheetFrame({
    super.key,
    required this.title,
    required this.child,
    this.description,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    // Clears the keyboard, or the home indicator when it is closed.
    final bottom = math.max(keyboard, media.viewPadding.bottom);

    final sheet = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: _SheetHandle()),
        const SizedBox(height: AppSpace.s6),
        Semantics(
          header: true,
          child: Text(
            title,
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 2),
            style: textTheme.headlineSmall,
          ),
        ),
        if (description != null) ...[
          const SizedBox(height: AppSpace.s2),
          Text(
            description!,
            style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
          ),
        ],
        const SizedBox(height: AppSpace.card),
        Flexible(child: _FadedEnd(child: child)),
        if (action != null) ...[const SizedBox(height: AppSpace.card), action!],
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.gutter,
        AppSpace.s3,
        AppSpace.gutter,
        bottom + AppSpace.s4,
      ),
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          primary: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  box.maxHeight + (usesLargeText(context) ? keyboard : 0),
            ),
            child: sheet,
          ),
        ),
      ),
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: context.colors.border,
      shape: const StadiumBorder(),
    ),
    child: const SizedBox(width: 40, height: 5),
  );
}

/// Fades the last lines of a scroll view while more content follows, in place of
/// a hard cut above the action. The fade also shows that the sheet scrolls.
class _FadedEnd extends StatefulWidget {
  const _FadedEnd({required this.child});

  final Widget child;

  @override
  State<_FadedEnd> createState() => _FadedEndState();
}

class _FadedEndState extends State<_FadedEnd> {
  final ValueNotifier<bool> _hasMore = ValueNotifier(false);

  bool _measure(ScrollMetrics metrics, int depth) {
    // A text field inside the content is a scroll view of its own.
    if (depth == 0 && metrics.axis == Axis.vertical) {
      _hasMore.value = metrics.extentAfter > 1;
    }
    return false;
  }

  @override
  void dispose() {
    _hasMore.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (note) => _measure(note.metrics, note.depth),
        child: NotificationListener<ScrollNotification>(
          onNotification: (note) => _measure(note.metrics, note.depth),
          child: widget.child,
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: IgnorePointer(
          child: ValueListenableBuilder<bool>(
            valueListenable: _hasMore,
            builder: (context, hasMore, _) => hasMore
                ? DockGround(
                    color: context.colors.surfaceSheet,
                    child: const SizedBox(width: double.infinity),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ),
    ],
  );
}
