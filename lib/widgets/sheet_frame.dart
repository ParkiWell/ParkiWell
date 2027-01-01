import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'liquid_glass.dart' show DockGround, GlassIconButton;

/// The frame of a bottom sheet: a grab handle, a title, scrolling content,
/// and an action that stays in view under it.
///
/// The content scrolls when large text or the keyboard makes the sheet
/// taller than the screen. With both at once the title and the action would
/// leave no room for the field being typed in. The sheet then keeps the height
/// it had without the keyboard and scrolls as a whole.
class SheetFrame extends StatelessWidget {
  final String title;

  /// See [SheetTitle.detail].
  final String? detail;
  final String? description;
  final Widget child;
  final Widget? action;

  /// False on the second step of a sheet, whose "Back" button is the way out.
  final bool showsClose;

  /// Whether the frame scrolls [child]. Otherwise [child] is a scroll view.
  final bool _isLong;

  const SheetFrame({
    super.key,
    required this.title,
    required this.child,
    this.detail,
    this.description,
    this.action,
    this.showsClose = true,
  }) : _isLong = false;

  /// A sheet that is long to read and has no text field.
  ///
  /// At large text the title scrolls away with the content, because one of
  /// several lines would leave little room for it. The button that closes the
  /// sheet always stays.
  const SheetFrame.long({
    super.key,
    required this.title,
    required this.child,
    this.action,
  }) : description = null,
       detail = null,
       showsClose = true,
       _isLong = true;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    // Clears the keyboard, or the home indicator when it is closed.
    final bottom = math.max(keyboard, media.viewPadding.bottom);

    final titleScrolls = _isLong && usesLargeText(context);
    final heading = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 2,
      child: SheetTitle(
        title,
        detail: detail,
        showsClose: showsClose && !titleScrolls,
      ),
    );

    final sheet = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (titleScrolls)
          _CloseLine(title)
        else ...[
          const Center(child: _SheetHandle()),
          SizedBox(height: showsClose ? AppSpace.s4 : AppSpace.s6),
          heading,
        ],
        if (description != null) ...[
          const SizedBox(height: AppSpace.s2),
          Text(
            description!,
            style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
          ),
        ],
        SizedBox(
          height: titleScrolls
              ? AppSpace.s2
              : (showsClose ? AppSpace.s4 : AppSpace.card),
        ),
        Flexible(
          child: _FadedEnd(
            child: !_isLong
                ? child
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (titleScrolls) ...[
                          ExcludeSemantics(child: heading),
                          const SizedBox(height: AppSpace.s4),
                        ],
                        child,
                      ],
                    ),
                  ),
          ),
        ),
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

/// The title of a sheet with a button that closes it.
///
/// A tall sheet leaves little space around it to tap, and a drag is hard with a
/// tremor, so the way out is a button in view.
class SheetTitle extends StatelessWidget {
  const SheetTitle(
    this.title, {
    super.key,
    this.detail,
    this.showsClose = true,
  });

  final String title;

  /// What belongs to the title, such as the strength of a medication. A screen
  /// reader reads it before the button.
  final String? detail;

  /// False on the second step of a sheet, which has a "Back" button.
  final bool showsClose;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.headlineSmall!;
    final heading = Semantics(
      header: true,
      // Beside the button, the name of a medication can be too long for the
      // line at an ordinary text size too.
      child: LayoutBuilder(
        builder: (context, box) => Text(
          title,
          style: style,
          textScaler: wholeWordScaler(
            context,
            texts: [title],
            style: style,
            width: box.maxWidth,
          ),
        ),
      ),
    );
    final text = detail == null
        ? heading
        : Semantics(
            container: true,
            explicitChildNodes: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                Text(detail!, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          );
    if (!showsClose) return text;
    final line =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            // The first line stands beside the middle of the button.
            padding: EdgeInsets.only(
              top: math.max(0, (AppSpace.target - line) / 2),
            ),
            child: text,
          ),
        ),
        const SizedBox(width: AppSpace.s3),
        const _CloseButton(),
      ],
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton();

  @override
  Widget build(BuildContext context) => GlassIconButton(
    icon: AppIcons.close,
    tooltip: 'Close',
    // A form with changes asks before it closes.
    onPressed: () => Navigator.maybePop(context),
  );
}

/// The top of a sheet whose title scrolls. A screen reader finds the title here,
/// before the button, as in every other sheet.
class _CloseLine extends StatelessWidget {
  const _CloseLine(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.topCenter,
    children: [
      const _SheetHandle(),
      Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              label: title,
              child: const SizedBox(height: AppSpace.target),
            ),
          ),
          const _CloseButton(),
        ],
      ),
    ],
  );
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
